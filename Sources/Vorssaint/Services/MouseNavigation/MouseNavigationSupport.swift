// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Raw values persist inside trackpad gesture mappings; never rename them.
enum MouseNavigationDirection: String, Codable, Hashable, CaseIterable {
    case back
    case forward
}

/// Why a look through the frontmost app's menus pressed nothing.
enum MouseNavigationMenuMiss: Equatable {
    /// Only items that read disabled carry the shortcuts, and none was
    /// pressed: the press was refused, or which item to press was unclear.
    case disabled
    /// The app answered every question and no item carries any of the
    /// shortcuts.
    case absent
    /// A question timed out or the search hit its cap, so the menus may
    /// still hold one of the shortcuts.
    case unanswered
}

enum MouseNavigationSupport {
    /// CoreGraphics numbers the first two side buttons after left, right and
    /// middle as 3 and 4. These are what standard Back and Forward buttons on
    /// multi-button mice expose when another driver has not remapped them.
    static let backButtonNumber: Int64 = 3
    static let forwardButtonNumber: Int64 = 4

    static func direction(forButtonNumber buttonNumber: Int64) -> MouseNavigationDirection? {
        switch buttonNumber {
        case backButtonNumber: return .back
        case forwardButtonNumber: return .forward
        default: return nil
        }
    }

    static func buttonNumber(for direction: MouseNavigationDirection) -> Int64 {
        direction == .back ? backButtonNumber : forwardButtonNumber
    }

    /// What apps declare the two commands as. Where a keyboard cannot type it,
    /// macOS moves the shortcut elsewhere and `MouseNavigationKeys` reports
    /// where it landed.
    static func commandCharacter(for direction: MouseNavigationDirection) -> String {
        direction == .back ? "[" : "]"
    }

    /// A key equivalent read back from the system is only usable as a single
    /// visible character: anything else means the answer did not come, and the
    /// declared bracket is the better guess.
    static func sanitizedCommandCharacter(_ keyEquivalent: String) -> String? {
        guard keyEquivalent.count == 1,
              let scalar = keyEquivalent.unicodeScalars.first,
              !CharacterSet.whitespacesAndNewlines.contains(scalar),
              !CharacterSet.controlCharacters.contains(scalar) else { return nil }
        return keyEquivalent
    }

    /// Whether a menu item carries the command being looked for.
    ///
    /// Menus report their shortcut key in upper case, whatever case the app
    /// wrote it in, so the comparison cannot be literal: on keyboards where the
    /// system moves Back onto a letter, the menu says "Ö" for a command written
    /// as ö. Both sides are measured, not assumed.
    static func matchesCommand(menuCharacter: String?,
                               menuModifiers: UInt32?,
                               character: String,
                               modifiers: UInt32) -> Bool {
        guard let menuCharacter, let menuModifiers else { return false }
        return menuCharacter.uppercased() == character.uppercased() && menuModifiers == modifiers
    }

    /// The modifier value a menu reports for a shortcut, from the modifiers the
    /// system put on it. Zero means Command alone; the other bits are Shift,
    /// Option and Control, and the last one marks a shortcut without Command.
    /// A shortcut written with an upper case letter carries Shift even when
    /// nobody asked for it, which is how menus have always spelled it.
    static func menuModifiers(shift: Bool, option: Bool, control: Bool,
                              command: Bool, character: String) -> UInt32 {
        var value: UInt32 = 0
        if shift || isUpperCaseLetter(character) { value |= 1 }
        if option { value |= 2 }
        if control { value |= 4 }
        if !command { value |= 8 }
        return value
    }

    private static func isUpperCaseLetter(_ character: String) -> Bool {
        guard let first = character.first, first.isLetter else { return false }
        return first.isUppercase
    }

    /// Only an explicit enabled state authorizes a keyboard fallback.
    /// Treat an absent state like a disabled item for the unique AX press.
    struct MenuMatches<Item> {
        private(set) var enabled: Item?
        private(set) var unconfirmed: [Item] = []

        mutating func record(_ item: Item, enabled state: Bool?) {
            if state == true {
                if enabled == nil { enabled = item }
            } else {
                unconfirmed.append(item)
            }
        }
    }

    /// The menu item to press for Back or Forward, the shortcut it carries,
    /// and whether it read enabled. For each shortcut the command may sit on,
    /// most likely first, `enabled` holds the first item found carrying it
    /// that read enabled, and `disabled` every other match.
    ///
    /// What a menu reports can trail the app: right after Forward, Finder and
    /// Safari still report Back as disabled for up to about a second, while
    /// their menu may already have it enabled. With no enabled item under any
    /// of the shortcuts, one that reads disabled is pressed all the same.
    /// AppKit carries out a press only when the app's menu has the item
    /// enabled at that moment, without validating it again, so an item that
    /// really is off stays untouched. It has to be the only item that carries
    /// any of the shortcuts, found by a search that read every menu: a key the
    /// Go menu kept from another keyboard can belong to another command, and
    /// an app can give an editing command the same key, so of two items either
    /// may be the one really enabled, and a search cut short may have missed
    /// the second. An enabled item under any shortcut comes first.
    static func itemToPress<Item>(enabled: [Item?], disabled: [[Item]], searchedInFull: Bool)
        -> (item: Item, shortcut: Int, readEnabled: Bool)? {
        if let index = enabled.firstIndex(where: { $0 != nil }), let item = enabled[index] {
            return (item, index, true)
        }
        let found = disabled.enumerated().flatMap { index, items in
            items.map { (shortcut: index, item: $0) }
        }
        guard searchedInFull, found.count == 1, let only = found.first else { return nil }
        return (only.item, only.shortcut, false)
    }

    /// Why a look through the menus that pressed nothing came up empty. An
    /// item that reads disabled means the app may well have the command,
    /// whether or not it was pressed.
    static func miss(sawDisabledItem: Bool, answeredInFull: Bool) -> MouseNavigationMenuMiss {
        if sawDisabledItem { return .disabled }
        return answeredInFull ? .absent : .unanswered
    }

    /// Whether a side click that pressed no menu command goes back to the
    /// app. Only an app that answered in full and has neither shortcut gets
    /// it: such an app may handle the raw button itself (an editor that
    /// navigates with it, a remote session that forwards it), and swallowing
    /// the click there leaves the button dead. A command that refused its
    /// press, or menus that did not answer, keep the click, since the app may
    /// well have the command. So does a press that landed on another app's
    /// window, a switch to another app while the menus were searched, or a
    /// pointer that moved onto another app's window: the click was never
    /// meant for that app.
    static func returnsClick(miss: MouseNavigationMenuMiss,
                             appStillInFront: Bool,
                             pressedOverApp: Bool,
                             pointerOverApp: Bool) -> Bool {
        miss == .absent && appStillInFront && pressedOverApp && pointerOverApp
    }

    /// Whether a trigger with no click of its own (a trackpad gesture) sends
    /// the side button a mouse would, once the menus pressed nothing. As for
    /// a returned click, only an app that answered in full and has neither
    /// shortcut gets it: a browser that keeps Back and Forward out of its
    /// menus navigates with the raw button. The button goes to the window
    /// under the pointer, so it is held back when that is another app's, and
    /// when another feature would take the button for itself.
    static func sendsSideButton(miss: MouseNavigationMenuMiss,
                                pointerOverApp: Bool,
                                buttonClaimed: Bool) -> Bool {
        miss == .absent && pointerOverApp && !buttonClaimed
    }

    /// Apps whose side buttons must reach them untouched. These handle Back
    /// and Forward themselves (or forward the raw press to a guest system),
    /// and none of them exposes the command as a menu bar item the AX path
    /// could press, so swallowing the click would silently drop navigation
    /// the user already had.
    static let passThroughBundleIDs: Set<String> = [
        // Virtualization and remote screens: the press belongs to the guest
        // or remote machine, not to a local menu command.
        "com.parallels.desktop.console",
        "com.vmware.fusion",
        "com.utmapp.UTM",
        "org.virtualbox.app.VirtualBoxVM",
        "com.apple.ScreenSharing",
        "com.microsoft.rdc.macos",
        "com.codeweavers.CrossOver",
        "com.isaacmarovitz.Whisky",
        "com.moonlight-stream.Moonlight",
    ]

    /// The browser family behind this prefix navigates with the side
    /// buttons natively on macOS and keeps Back and Forward out of the
    /// menu bar entirely. One prefix covers every release channel of the
    /// family, including its mail client.
    static let passThroughBundleIDPrefixes = ["org.mozilla."]

    static func nativeWebHandlers(urlHandlers: Set<String>,
                                  documentHandlers: Set<String>) -> Set<String> {
        urlHandlers.intersection(documentHandlers)
    }

    static func shouldRefreshWebHandlers(isApplicationActivation: Bool,
                                         activatedPID: pid_t?,
                                         ownPID: pid_t) -> Bool {
        !isApplicationActivation || activatedPID == ownPID
    }

    static func shouldPassThrough(bundleIdentifier: String?,
                                  webURLHandlers: Set<String> = []) -> Bool {
        guard let bundleIdentifier else { return false }
        if passThroughBundleIDs.contains(bundleIdentifier) { return true }
        if passThroughBundleIDPrefixes.contains(where: { bundleIdentifier.hasPrefix($0) }) {
            return true
        }
        // Third-party browsers normally own Back and Forward themselves.
        // Apple apps stay on the menu-command path, including the system browser.
        return !bundleIdentifier.hasPrefix("com.apple.")
            && webURLHandlers.contains(bundleIdentifier)
    }

    /// AppKit's Accessibility identifiers for its open and save dialogs (#4635).
    static let filePanelIdentifiers: Set<String> = ["open-panel", "save-panel"]

    static func isFilePanel(identifier: String?) -> Bool {
        identifier.map(filePanelIdentifiers.contains) ?? false
    }

    /// A sheet can share its window number with its parent. Keep the actual
    /// focused element too, so a new sheet cannot inherit a queued press.
    struct FilePanel: Equatable {
        let pid: pid_t
        let windowID: UInt32
        let identifier: String
        let element: CFTypeRef

        init?(pid: pid_t, windowID: UInt32?, identifier: String?, element: CFTypeRef) {
            guard pid > 0, let windowID, windowID > 0,
                  let identifier, isFilePanel(identifier: identifier) else { return nil }
            self.pid = pid
            self.windowID = windowID
            self.identifier = identifier
            self.element = element
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.pid == rhs.pid && lhs.windowID == rhs.windowID && lhs.identifier == rhs.identifier
                && CFEqual(lhs.element, rhs.element)
        }

        func accepts(frontPID: pid_t?, receiver: UInt32?, owner: pid_t?) -> Bool {
            frontPID == pid && receiver == windowID && owner == pid
        }
    }

    /// A sheet can replace the focused element without changing the window number.
    struct Focus<Element: AnyObject> {
        let element: Element
        let windowID: UInt32?
        let panel: FilePanel?

        func stillTargetsMenu(_ current: Self?, receiver: UInt32?) -> Bool {
            guard let windowID, windowID > 0, windowID == receiver, panel == nil,
                  let current, current.windowID == windowID, current.panel == nil else { return false }
            return CFEqual(element, current.element)
        }
    }

    enum Route: Equatable {
        case native
        case menu
        case panel(FilePanel)

        static func press(native: Bool, excluded: Bool, frontPID: pid_t?, panel: FilePanel?,
                          receiver: UInt32?, owner: @autoclosure () -> pid_t?) -> Self {
            guard !excluded, let frontPID, frontPID > 0 else { return .native }
            guard let panel else { return native ? .native : .menu }
            return panel.accepts(frontPID: frontPID, receiver: receiver, owner: owner()) ? .panel(panel) : .native
        }

        func stillTargets(_ focus: FilePanel?, frontPID: pid_t?, receiver: UInt32?, owner: pid_t?) -> Bool {
            guard case .panel(let panel) = self, panel == focus else { return false }
            return panel.accepts(frontPID: frontPID, receiver: receiver, owner: owner)
        }

        static let menuLifetime: TimeInterval = 2

        /// A large menu can take over a second to build. Allow that work
        /// within a hard deadline, without extending the queue wait limit.
        func isCurrent(age: TimeInterval, searched: TimeInterval) -> Bool {
            guard self == .menu else { return age < 0.25 }
            return age < Self.menuLifetime && age - max(searched, 0) < 0.75
        }
    }

    /// A mapping or focus change during a drag cannot split the button pair.
    struct Gestures {
        private var swallowed: Set<Int64> = []

        mutating func begin(_ button: Int64, route: Route) {
            if route == .native { swallowed.remove(button) }
            else { swallowed.insert(button) }
        }

        mutating func consumes(_ button: Int64, released: Bool) -> Bool {
            released ? swallowed.remove(button) != nil : swallowed.contains(button)
        }
    }
}
