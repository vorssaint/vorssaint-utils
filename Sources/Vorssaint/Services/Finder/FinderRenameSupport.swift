// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

enum FinderRenameSupport {
    private static let editableRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox", "AXSecureTextField",
    ]

    static func acceptsFocusedRole(_ role: String?) -> Bool {
        guard let role else { return false }
        return !editableRoles.contains(role)
    }

    /// Return and the keypad's Enter, the two keys Finder renames with.
    static func isOpenKey(keyCode: Int64, modifiers: GlobalShortcutModifiers) -> Bool {
        modifiers.isEmpty && (keyCode == Int64(kVK_Return) || keyCode == Int64(kVK_ANSI_KeypadEnter))
    }

    /// Return also confirms dialogs, menus and names being typed, so only the
    /// places that list files count, rather than anything that is not a text
    /// field. The desktop is a plain group that belongs to no window.
    static func isFileView(role: String?, inWindow: Bool) -> Bool {
        switch role {
        case "AXOutline", "AXList", "AXBrowser": return inWindow
        case "AXGroup": return !inWindow
        default: return false
        }
    }

    /// Follows one press of Return from down to up. A press turned into
    /// another key has to be let go as that key too: otherwise macOS keeps it
    /// held, and the next one reaches Finder as a repeat, which it ignores.
    struct OpenPress {
        enum Route { case pass, open, swallow }

        private var heldKey: Int64?

        mutating func down(_ keyCode: Int64, isRepeat: Bool, opens: @autoclosure () -> Bool) -> Route {
            if isRepeat { return heldKey == keyCode ? .swallow : .pass }
            guard opens() else { return .pass }
            heldKey = keyCode
            return .open
        }

        mutating func up(_ keyCode: Int64) -> Route {
            guard heldKey == keyCode else { return .pass }
            heldKey = nil
            return .open
        }
    }
}
