// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// Keep Awake as a menu bar item: a cup that is full while a session runs. The
/// cups come from KeepingYouAwake, see Resources/Images/LICENSE-KeepingYouAwake.txt.
/// The manager stays the only owner of sessions, timers and battery rules.
struct KeepAwakeMenuBarControl: MenuBarControlProvider {
    static let id = "action.keepAwake"

    static func imageName(isActive: Bool) -> String {
        isActive ? "keepingyouawake-active" : "keepingyouawake-inactive"
    }

    let controls = [MenuBarControl(id: id, feature: .keepAwake, kind: .toggle, symbolName: "mug",
                                   imageName: imageName(isActive: false))]

    func title(of control: MenuBarControl) -> String { L10n.shared.s.keepAwakeTitle }

    func makeBinding(for control: MenuBarControl) -> MenuBarControlBinding {
        let manager = KeepAwakeManager.shared
        let changes = Publishers.MergeMany(
            manager.$isActive.map { _ in }.eraseToAnyPublisher(),
            manager.$endDate.map { _ in }.eraseToAnyPublisher(),
            manager.$activeAutomationConditions.map { _ in }.eraseToAnyPublisher(),
            manager.$waitingForPower.map { _ in }.eraseToAnyPublisher())
        return MenuBarControlBinding(
            changes: changes.eraseToAnyPublisher(),
            state: {
                MenuBarControlState(value: manager.isActive ? .on : .off,
                                    symbolName: manager.isActive ? "mug.fill" : "mug",
                                    imageName: Self.imageName(isActive: manager.isActive),
                                    detail: Self.status(manager))
            },
            perform: {
                let starts = !manager.isActive
                manager.toggle()
                if starts { Self.explainRefusal(manager) }
            },
            commands: { Self.commands(manager) })
    }

    private static func status(_ manager: KeepAwakeManager) -> String {
        let s = L10n.shared.s
        guard manager.isActive else { return s.keepAwakeNormalRules }
        if manager.sessionTrigger == .automation || manager.waitingForPower {
            return FeatureStrings.keepAwakeAutomation(L10n.shared.language)
                .activeStatus(for: manager.activeAutomationConditions,
                              waitingForPower: manager.waitingForPower)
        }
        // The end time rather than the time left, which would need a timer.
        guard let end = manager.endDate else { return s.keepAwakeUntilDisabled }
        return "\(s.keepAwakeUntilLabel) \(end.formatted(date: .omitted, time: .shortened))"
    }

    private static func commands(_ manager: KeepAwakeManager) -> [MenuBarControlCommand] {
        let s = L10n.shared.s
        var commands: [MenuBarControlCommand] = []
        if let percent = manager.batteryProtectionPercent() {
            commands.append(MenuBarControlCommand(
                title: KeepAwakeCard.batteryNote(percent, L10n.shared.language), run: nil))
        }
        if manager.isActive {
            commands.append(MenuBarControlCommand(title: s.menuDisableAwake) {
                // The session can end by itself while the menu is open.
                if manager.isActive { manager.toggle() }
            })
        }
        commands.append(MenuBarControlCommand(title: s.menuActivateFor, run: nil))
        commands += DurationPicker.choices.map { minutes in
            MenuBarControlCommand(title: DurationPicker.title(for: minutes, s),
                                  isChecked: manager.isActive && manager.sessionMinutes == minutes) {
                manager.activate(minutes: minutes)
                explainRefusal(manager)
            }
        }
        return commands
    }

    /// Battery protection ends a session as it starts, and macOS can refuse
    /// the assertion. The panel shows why; a click in the menu bar has to too.
    private static func explainRefusal(_ manager: KeepAwakeManager) {
        guard !manager.isActive else { return }
        let language = L10n.shared.language
        if let percent = manager.batteryProtectionPercent() {
            QuickToolHUD.show(icon: "battery.25percent",
                              message: KeepAwakeCard.batteryNote(percent, language), showsFullMessage: true)
        } else {
            QuickToolHUD.show(icon: "exclamationmark.triangle",
                              message: FeatureStrings.quickToggles(language).actionFailed)
        }
    }
}
