// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

extension QuickToggleAction {
    /// The same id as the action's Command Bar row.
    var menuBarControlID: String? { menuBarKind == nil ? nil : "action.\(rawValue)" }

    /// Nil keeps an action out of the menu bar. An icon there has to stay true
    /// while no panel is open, and has to be safe to click by accident.
    var menuBarKind: MenuBarControl.Kind? {
        switch self {
        case .darkMode, .micMute: return .toggle
        case .quitAllApps, .ejectDisks, .lockScreen, .displayOff, .screenSaver: return .action
        // Permanent, so it stays behind the panel and its confirmation.
        case .emptyTrash: return nil
        // Read when the panel opens and announced by nobody: the Finder and
        // the keyboard's own keys change them behind the icon's back.
        case .keyboardLight, .hiddenFiles, .desktopIcons: return nil
        }
    }

    fileprivate var menuBarSymbolName: String {
        switch self {
        case .darkMode: return "moon"
        case .micMute: return "mic.slash"
        case .quitAllApps: return "xmark.app"
        case .ejectDisks: return "eject.fill"
        case .lockScreen: return "lock.fill"
        case .displayOff: return "display"
        case .screenSaver: return "sparkles.tv"
        case .keyboardLight, .emptyTrash, .hiddenFiles, .desktopIcons: return "togglepower"
        }
    }
}

/// The quick toggles as menu bar items. The services keep the state and the
/// safeguards; an item only shows the first and asks for the second.
struct QuickToggleMenuBarControls: MenuBarControlProvider {
    private static let appearanceChanged = Notification.Name("AppleInterfaceThemeChangedNotification")

    var controls: [MenuBarControl] {
        QuickToggleAction.allCases.compactMap { action in
            guard let id = action.menuBarControlID, let kind = action.menuBarKind else { return nil }
            return MenuBarControl(id: id, feature: action.feature, kind: kind,
                                  symbolName: action.menuBarSymbolName)
        }
    }

    private func action(for control: MenuBarControl) -> QuickToggleAction? {
        QuickToggleAction.allCases.first { $0.menuBarControlID == control.id }
    }

    func title(of control: MenuBarControl) -> String {
        let language = L10n.shared.language
        let strings = FeatureStrings.quickToggles(language)
        switch action(for: control) {
        case .darkMode: return FeatureStrings.appearance(language).label
        case .micMute: return L10n.shared.s.micMuteName
        case .quitAllApps: return strings.quitAllTitle
        case .ejectDisks: return strings.ejectTitle
        case .lockScreen: return strings.lockScreenTitle
        case .displayOff: return strings.displayOffTitle
        case .screenSaver: return strings.screenSaverTitle
        case .keyboardLight, .emptyTrash, .hiddenFiles, .desktopIcons, nil: return ""
        }
    }

    func makeBinding(for control: MenuBarControl) -> MenuBarControlBinding {
        switch action(for: control) {
        case .micMute: return micMuteBinding()
        case .darkMode: return darkModeBinding()
        case let action: return actionBinding(action, symbolName: control.symbolName)
        }
    }

    private func micMuteBinding() -> MenuBarControlBinding {
        let mic = MicMuteService.shared
        return MenuBarControlBinding(
            changes: Publishers.Merge(mic.$isMuted.map { _ in }, mic.$warning.map { _ in }).eraseToAnyPublisher(),
            state: {
                // A warning means some input did not confirm, so neither
                // "on" nor "off" would be true.
                MenuBarControlState(value: mic.warning != nil ? .unknown : (mic.isMuted ? .on : .off),
                                    symbolName: mic.controlSymbol,
                                    problem: mic.warning?.message)
            },
            perform: { mic.toggle() })
    }

    private func darkModeBinding() -> MenuBarControlBinding {
        let toggles = QuickTogglesService.shared
        let external = DistributedNotificationCenter.default().publisher(for: Self.appearanceChanged)
        return MenuBarControlBinding(
            changes: Publishers.Merge(toggles.$states.map { _ in }, external.map { _ in }).eraseToAnyPublisher(),
            state: {
                let text = FeatureStrings.appearance(L10n.shared.language)
                let isDark = toggles.systemAppearanceIsDark
                return MenuBarControlState(value: isDark.map { $0 ? .on : .off } ?? .unknown,
                                           symbolName: isDark == true ? "moon.fill" : "sun.max",
                                           detail: isDark.map { $0 ? text.dark : text.light },
                                           problem: Self.failure(.darkMode))
            },
            perform: { toggles.toggleDarkMode() })
    }

    private func actionBinding(_ action: QuickToggleAction?, symbolName: String) -> MenuBarControlBinding {
        let toggles = QuickTogglesService.shared
        return MenuBarControlBinding(
            changes: toggles.$states.map { _ in }.eraseToAnyPublisher(),
            state: {
                MenuBarControlState(value: .none, symbolName: symbolName,
                                    problem: action.flatMap(Self.failure))
            },
            perform: {
                switch action {
                case .quitAllApps:
                    let window = QuitAppsPanelController.shared
                    if window.isOpen { window.close() } else { toggles.showQuitApps() }
                case .ejectDisks: toggles.ejectAllDisks()
                case .lockScreen: toggles.lockScreen()
                case .displayOff: toggles.turnDisplayOff()
                case .screenSaver: toggles.startScreenSaver()
                case .darkMode, .micMute, .keyboardLight, .emptyTrash, .hiddenFiles, .desktopIcons, nil: break
                }
            })
    }

    private static func failure(_ action: QuickToggleAction) -> String? {
        QuickTogglesService.shared.state(for: action) == .failed
            ? FeatureStrings.quickToggles(L10n.shared.language).actionFailed : nil
    }
}
