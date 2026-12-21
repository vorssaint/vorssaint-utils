// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Turns the fixed Space order on and off from a global shortcut (issue
/// #3605), so it can be let go for a moment, before making a window full
/// screen, and held again afterwards. The key follows its own switch rather
/// than the feature's, since it has to work while the order is not held.
final class SpacesOrderShortcut: ObservableObject {
    static let shared = SpacesOrderShortcut()

    /// True when macOS refused the combination, so Settings can say so.
    @Published private(set) var shortcutRegistrationFailed = false

    private let hotkey = QuickToolHotkey(id: 82)

    private init() {
        hotkey.onPress = { Self.toggle() }
    }

    func syncWithPreferences() {
        let enabled = AppFeature.spacesOrder.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.spacesOrderShortcutEnabled)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled,
                                                  shortcut: GlobalShortcutRole.spacesOrder.savedShortcut,
                                                  storageKey: DefaultsKey.spacesOrderShortcut)
    }

    /// Flips the order and says which way it went, since nothing else on
    /// screen changes until the next Space switch.
    static func toggle() {
        guard AppFeature.spacesOrder.isAvailable else { return }
        let held = SpacesOrderHold.shared.toggle()
        let text = SpacesOrderStrings.localized(L10n.shared.language)
        QuickToolHUD.show(icon: AppFeature.spacesOrder.symbolName,
                          message: held ? text.fixedHUD : text.rearrangingHUD)
    }
}
