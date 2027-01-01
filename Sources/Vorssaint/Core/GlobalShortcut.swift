// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

struct GlobalShortcutModifiers: OptionSet, Hashable {
    let rawValue: Int

    init(rawValue: Int) {
        self.rawValue = rawValue
    }

    static let control = GlobalShortcutModifiers(rawValue: 1 << 0)
    static let option = GlobalShortcutModifiers(rawValue: 1 << 1)
    static let shift = GlobalShortcutModifiers(rawValue: 1 << 2)
    static let command = GlobalShortcutModifiers(rawValue: 1 << 3)

    static let validMask: GlobalShortcutModifiers = [.control, .option, .shift, .command]

    var hasPrimaryModifier: Bool {
        contains(.control) || contains(.option) || contains(.command)
    }

    var cgFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if contains(.control) { flags.insert(.maskControl) }
        if contains(.option) { flags.insert(.maskAlternate) }
        if contains(.shift) { flags.insert(.maskShift) }
        if contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    var carbonFlags: UInt32 {
        var flags = UInt32(0)
        if contains(.control) { flags |= UInt32(controlKey) }
        if contains(.option) { flags |= UInt32(optionKey) }
        if contains(.shift) { flags |= UInt32(shiftKey) }
        if contains(.command) { flags |= UInt32(cmdKey) }
        return flags
    }

    var keyCaps: [String] {
        var caps: [String] = []
        if contains(.control) { caps.append("⌃") }
        if contains(.option) { caps.append("⌥") }
        if contains(.shift) { caps.append("⇧") }
        if contains(.command) { caps.append("⌘") }
        return caps
    }

    var storageTokens: [String] {
        var tokens: [String] = []
        if contains(.control) { tokens.append("control") }
        if contains(.option) { tokens.append("option") }
        if contains(.shift) { tokens.append("shift") }
        if contains(.command) { tokens.append("command") }
        return tokens
    }

    init(cgFlags: CGEventFlags) {
        var modifiers: GlobalShortcutModifiers = []
        if cgFlags.contains(.maskControl) { modifiers.insert(.control) }
        if cgFlags.contains(.maskAlternate) { modifiers.insert(.option) }
        if cgFlags.contains(.maskShift) { modifiers.insert(.shift) }
        if cgFlags.contains(.maskCommand) { modifiers.insert(.command) }
        self = modifiers
    }

    init(eventFlags: NSEvent.ModifierFlags) {
        var modifiers: GlobalShortcutModifiers = []
        if eventFlags.contains(.control) { modifiers.insert(.control) }
        if eventFlags.contains(.option) { modifiers.insert(.option) }
        if eventFlags.contains(.shift) { modifiers.insert(.shift) }
        if eventFlags.contains(.command) { modifiers.insert(.command) }
        self = modifiers
    }
}

struct GlobalShortcut: Equatable, Hashable {
    let keyCode: Int64
    let modifiers: GlobalShortcutModifiers

    init(keyCode: Int64, modifiers: GlobalShortcutModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers.intersection(.validMask)
    }

    init?(storageValue: String) {
        self.init(storageValue: storageValue, requiringModifier: true)
    }

    init?(storageValue: String, requiringModifier: Bool) {
        guard let separator = storageValue.firstIndex(of: ":"),
              let keyCode = Int64(storageValue[storageValue.index(after: separator)...])
        else { return nil }
        var modifiers: GlobalShortcutModifiers = []
        for token in storageValue[..<separator].split(separator: "+") {
            switch token {
            case "control": modifiers.insert(.control)
            case "option": modifiers.insert(.option)
            case "shift": modifiers.insert(.shift)
            case "command": modifiers.insert(.command)
            default: return nil
            }
        }
        self.init(keyCode: keyCode, modifiers: modifiers)
        guard requiringModifier ? isValid || isModifierKeyTrigger : hasPrintableKey else { return nil }
    }

    /// A right-hand modifier pressed on its own, which only dictation records
    /// (`GlobalShortcutRole.allowsModifierKeyTrigger`). It is heard, never
    /// registered, so the same key keeps working in every other combination.
    var isModifierKeyTrigger: Bool {
        modifiers.isEmpty && ModifierKeyTrigger.supports(keyCode)
    }

    /// "Right ⌘" and so on, in the Super key's own words for these keys.
    private var modifierKeyTriggerLabel: String? {
        guard isModifierKeyTrigger,
              let source = SuperKeySource.allCases.first(where: { $0 != .capsLock && $0.keyCode == keyCode })
        else { return nil }
        return FeatureStrings.superKey(L10n.shared.language).sourceLabel(source)
    }

    /// Delete on its own means "take the shortcut off" while a shortcut field
    /// is listening, which is how every shortcut field on this system behaves.
    /// Held together with Control, Option or Command it is an ordinary key and
    /// records like any other.
    static func clearsShortcut(keyCode: Int64, modifiers: GlobalShortcutModifiers) -> Bool {
        guard keyCode == Int64(kVK_Delete) || keyCode == Int64(kVK_ForwardDelete)
        else { return false }
        return !modifiers.hasPrimaryModifier
    }

    static let keepAwakeDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_K),
                                                 modifiers: [.control, .option, .command])
    static let shelfDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_D),
                                             modifiers: [.control, .option, .command])
    static let switcherDefault = GlobalShortcut(keyCode: Int64(kVK_Tab),
                                                modifiers: [.command])
    static let switcherWindowDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_Grave),
                                                      modifiers: [.command])
    // Opt-in only: the existing app and current-app window shortcuts keep their behavior.
    static let switcherAllWindowsDefault = GlobalShortcut(keyCode: Int64(kVK_Tab),
                                                          modifiers: [.option])
    static let clipboardDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_V),
                                                 modifiers: [.control, .option, .command])
    static let soundOutputSwitcherDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_S),
                                                           modifiers: [.control, .option, .command])
    static let displayBrightnessDecreaseDefault = GlobalShortcut(
        keyCode: Int64(kVK_ANSI_Minus), modifiers: [.shift, .command])
    static let displayBrightnessIncreaseDefault = GlobalShortcut(
        keyCode: Int64(kVK_ANSI_Equal), modifiers: [.shift, .command])
    static let keyboardBrightnessDecreaseDefault = GlobalShortcut(
        keyCode: Int64(kVK_ANSI_Minus), modifiers: [.option, .command])
    static let keyboardBrightnessIncreaseDefault = GlobalShortcut(
        keyCode: Int64(kVK_ANSI_Equal), modifiers: [.option, .command])
    static let windowLayoutLeftDefault = GlobalShortcut(keyCode: Int64(kVK_LeftArrow),
                                                        modifiers: [.control, .option])
    static let windowLayoutRightDefault = GlobalShortcut(keyCode: Int64(kVK_RightArrow),
                                                         modifiers: [.control, .option])
    static let windowLayoutTopDefault = GlobalShortcut(keyCode: Int64(kVK_UpArrow),
                                                       modifiers: [.control, .option])
    static let windowLayoutBottomDefault = GlobalShortcut(keyCode: Int64(kVK_DownArrow),
                                                          modifiers: [.control, .option])
    static let windowLayoutTopLeftDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_U),
                                                           modifiers: [.control, .option])
    static let windowLayoutTopRightDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_I),
                                                            modifiers: [.control, .option])
    static let windowLayoutBottomLeftDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_J),
                                                              modifiers: [.control, .option])
    static let windowLayoutBottomRightDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_K),
                                                               modifiers: [.control, .option])
    static let windowLayoutMaximizeDefault = GlobalShortcut(keyCode: Int64(kVK_Return),
                                                            modifiers: [.control, .option])
    static let windowLayoutCenterDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_C),
                                                          modifiers: [.control, .option])
    static let windowLayoutRestoreDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_R),
                                                           modifiers: [.control, .option])
    static let windowLayoutLeftThirdDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_D),
                                                             modifiers: [.control, .option])
    static let windowLayoutCenterThirdDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_F),
                                                               modifiers: [.control, .option])
    static let windowLayoutRightThirdDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_G),
                                                              modifiers: [.control, .option])
    static let windowLayoutLeftTwoThirdsDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_E),
                                                                 modifiers: [.control, .option])
    static let windowLayoutRightTwoThirdsDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_T),
                                                                  modifiers: [.control, .option])
    static let windowLayoutNextDisplayDefault = GlobalShortcut(keyCode: Int64(kVK_RightArrow),
                                                               modifiers: [.control, .option, .command])
    static let windowDirectionalDefault = GlobalShortcut(keyCode: Int64(kVK_Space),
                                                         modifiers: [.control, .option])
    // The key beside the modifiers, so one left hand presses it, on the
    // free control-option-command layer.
    static let pointerNextDisplayDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_Z),
                                                          modifiers: [.control, .option, .command])
    // Quick tools. Paste plain follows the universal "Paste and Match Style"
    // combination; the others use the free ⌃⌥⌘ letters.
    static let pastePlainDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_V),
                                                  modifiers: [.shift, .option, .command])
    static let finderRenameDefault = GlobalShortcut(keyCode: Int64(kVK_F2), modifiers: [])
    static let colorPickerDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_C),
                                                   modifiers: [.control, .option, .command])
    static let screenOCRDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_T),
                                                 modifiers: [.control, .option, .command])
    // B for a barcode, on the same free control-option-command layer. Off
    // until the person turns the shortcut on, so an update takes no key.
    static let screenQRDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_B),
                                                modifiers: [.control, .option, .command])
    static let micMuteDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_M),
                                               modifiers: [.control, .option, .command])
    // Fallback for Quit all apps (issue #855). The shortcut stays off until the
    // user turns it on and records a combination; nothing is stolen by default.
    static let quitAllDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_Q),
                                                           modifiers: [.control, .option, .command])
    // O for "others", beside Quit all on the same layer.
    static let quitAllExceptFrontDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_O),
                                                              modifiers: [.control, .option, .command])
    // W for webcam, on the same free control-option-command layer.
    static let cameraPreviewDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_W),
                                                     modifiers: [.control, .option, .command])
    // V for Vorssaint: the quick launcher's own combination.
    static let quickLauncherDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_V),
                                                     modifiers: [.control, .command])
    // Default screenshot shortcut on the available control-option-command layer.
    static let screenshotDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_4),
                                                  modifiers: [.control, .option, .command])
    static let screenshotScrollingDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_4),
                                                           modifiers: [.control, .option, .shift, .command])
    // Full screen sits beside the selector's 4 and the recorder's 5.
    static let screenshotFullScreenDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_3),
                                                            modifiers: [.control, .option, .command])
    static let screenshotUploadDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_U),
                                                        modifiers: [.control, .option, .command])
    // E opens the latest capture in the editor, beside the capture shortcut.
    static let screenshotLastCaptureDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_E),
                                                             modifiers: [.control, .option, .command])
    // H opens capture history, on the same free control-option-command layer.
    static let recentCapturesDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_H),
                                                      modifiers: [.control, .option, .command])
    // P opens a copied image in the editor, beside the other screenshot tools.
    static let screenshotClipboardDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_P),
                                                           modifiers: [.control, .option, .command])
    // Space for the wheel, on the same free control-option-command layer.
    static let radialMenuDefault = GlobalShortcut(keyCode: Int64(kVK_Space),
                                                  modifiers: [.control, .option, .command])
    // N for notes, on the same free control-option-command layer.
    static let scratchpadDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_N),
                                                  modifiers: [.control, .option, .command])
    // I for island, on the same free control-option-command layer.
    static let notchDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_I),
                                             modifiers: [.control, .option, .command])
    // L for library (S already belongs to the sound output switcher), on the
    // same free control-option-command layer.
    static let snippetLibraryDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_L),
                                                      modifiers: [.control, .option, .command])
    // Option-Space, the combination mature launchers settled on: one thumb
    // and one finger, mirroring the system search's Command-Space without
    // fighting it for the key. Registered as a hotkey it never types the
    // narrow space some layouts put on that combination.
    static let commandBarDefault = GlobalShortcut(keyCode: Int64(kVK_Space),
                                                  modifiers: [.option])
    // Next to the screenshot's 4, on the same free control-option-command
    // layer, matching how the system numbers its own capture keys.
    static let screenRecorderDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_5),
                                                      modifiers: [.control, .option, .command])
    // The emoji grid's key: the system picker's own ⌃⌘Space, so the person who
    // takes it over keeps the muscle memory and only the grid changes.
    static let commandBarEmojiDefault = GlobalShortcut(keyCode: Int64(kVK_Space),
                                                       modifiers: [.control, .command])
    // Dictation is held while speaking, so its key sits under the left index
    // finger beside the modifiers: F on the free control-option-command
    // layer, which macOS leaves unassigned. It only registers once the
    // feature is installed and switched on.
    static let dictationDefault = GlobalShortcut(keyCode: Int64(kVK_ANSI_F),
                                                 modifiers: [.control, .option, .command])

    static func saved(for key: String, fallback: GlobalShortcut) -> GlobalShortcut {
        if let raw = UserDefaults.standard.string(forKey: key),
           let shortcut = GlobalShortcut(storageValue: raw) {
            return shortcut
        }
        return fallback
    }

    var storageValue: String {
        "\(modifiers.storageTokens.joined(separator: "+")):\(keyCode)"
    }

    /// The range a virtual key code can occupy. A stored shortcut is just
    /// text, and it can arrive edited by hand or through an imported settings
    /// file, so the number is checked before anything converts it into the
    /// narrower types the system APIs take.
    static let keyCodeRange: ClosedRange<Int64> = 0...0xFFFF

    var hasUsableKeyCode: Bool { Self.keyCodeRange.contains(keyCode) }

    var hasPrintableKey: Bool { hasUsableKeyCode && keyLabel != nil }

    var isValid: Bool {
        hasPrintableKey
            && (modifiers.hasPrimaryModifier || Self.standaloneFunctionKeys.contains(keyCode))
    }

    var displayString: String {
        if let label = modifierKeyTriggerLabel { return label }
        let label = keyLabel ?? "Key \(keyCode)"
        let needsSeparator = label.count == 1
            && label.rangeOfCharacter(from: .alphanumerics) == nil
        return modifiers.keyCaps.joined() + (needsSeparator ? " " : "") + label
    }

    var keyCaps: [String] {
        if let label = modifierKeyTriggerLabel { return [label] }
        return modifiers.keyCaps + [keyLabel ?? "Key \(keyCode)"]
    }

    /// The shorter way to press a shortcut matching the configured Super key.
    func superKeyAlternative(sourceLabel: String,
                             superKeyModifiers: GlobalShortcutModifiers) -> String? {
        guard superKeyModifiers.hasPrimaryModifier,
              modifiers == superKeyModifiers,
              let key = keyCaps.last else { return nil }
        return "\(sourceLabel) + \(key)"
    }

    var carbonKeyCode: UInt32 {
        UInt32(exactly: keyCode) ?? 0
    }

    var carbonModifiers: UInt32 {
        modifiers.carbonFlags
    }

    /// Every flag a real press of this combination carries, for the places
    /// that have to synthesize one. The modifiers alone are not enough: the
    /// arrows, the F keys and the navigation block reach the system with the
    /// function flag on, the arrows and the keypad with the numeric pad flag
    /// on, and a synthesized press missing them matches no system-wide
    /// shortcut at all, even though the app in front still receives the key
    /// (issue #401, measured here: a shortcut on Control-Command-Right never
    /// fires without the function flag and always fires with it).
    var syntheticEventFlags: CGEventFlags {
        var flags = modifiers.cgFlags
        if Self.functionKeys.contains(keyCode) { flags.insert(.maskSecondaryFn) }
        if Self.numericPadKeys.contains(keyCode) { flags.insert(.maskNumericPad) }
        return flags
    }

    /// The function key group as this system defines it: the F row, the
    /// navigation block and the arrows.
    private static let functionKeys: Set<Int64> = Set(([
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
        kVK_Help, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete,
        kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
    ] as [Int]).map(Int64.init))

    /// Function-row keys are safe without modifiers: unlike a bare letter,
    /// taking one never makes ordinary typing impossible. This also lets F2
    /// serve as Finder's familiar Rename key.
    private static let standaloneFunctionKeys: Set<Int64> = Set(([
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ] as [Int]).map(Int64.init))

    /// The keypad, plus the arrows, which this system counts as part of it.
    private static let numericPadKeys: Set<Int64> = Set(([
        kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4,
        kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
        kVK_ANSI_KeypadClear, kVK_ANSI_KeypadDecimal, kVK_ANSI_KeypadDivide, kVK_ANSI_KeypadEnter,
        kVK_ANSI_KeypadEquals, kVK_ANSI_KeypadMinus, kVK_ANSI_KeypadMultiply, kVK_ANSI_KeypadPlus,
        kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
    ] as [Int]).map(Int64.init))

    /// Paste as plain text ultimately posts the standard paste command. When
    /// that same command is its configured global shortcut, the registration
    /// must be released briefly or it catches the synthesized paste again.
    /// The key is the one the synthesized paste presses on the current
    /// keyboard, which is not always the QWERTY V key.
    var isStandardPasteCommand: Bool {
        keyCode == Int64(Self.pasteKeyCode) && modifiers == [.command]
    }

    /// `tolerating` lists modifiers that may be held beyond the shortcut's own
    /// without breaking the match. The switcher session passes its opening
    /// shortcut's modifiers here: they are necessarily still down while the
    /// panel is up, so a window shortcut like ⌥Tab must match even though ⌘ is
    /// held for the session (issue #187).
    func matches(event: CGEvent,
                 allowingExtraShift: Bool = false,
                 tolerating extra: GlobalShortcutModifiers = []) -> Bool {
        guard event.getIntegerValueField(.keyboardEventKeycode) == keyCode else { return false }
        return modifiersMatch(event: event, allowingExtraShift: allowingExtraShift, tolerating: extra)
    }

    func matches(keyCode: Int64, modifiers actual: GlobalShortcutModifiers) -> Bool {
        keyCode == self.keyCode && actual == modifiers
    }

    /// Layout-tolerant match: true when the pressed key would type the same
    /// character this shortcut displays. Key codes are positions on a US
    /// keyboard, so a default like ⌘` lands on a different position for ABNT2
    /// or German layouts, sometimes behind Shift or Option; the user goes by
    /// the character shown in Settings, not by the invisible ANSI position
    /// (issue #187). The character comes from the event itself, the same
    /// signal the switcher's search uses, so dead keys resolve identically.
    func matchesByCharacter(event: CGEvent,
                            tolerating extra: GlobalShortcutModifiers = []) -> Bool {
        let actual = GlobalShortcutModifiers(cgFlags: event.flags)
        // The shortcut's own modifiers must be down; Shift or Option on top is
        // tolerated because many layouts need them to produce the character,
        // and the caller may tolerate more (a session's held modifiers). Asked
        // before the label, since this runs for every key the tap sees.
        guard actual.intersection(modifiers) == modifiers,
              actual.subtracting(modifiers).subtracting([.shift, .option])
                  .subtracting(extra).isEmpty
        else { return false }
        guard let label = keyLabel, label.count == 1 else { return false }
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: chars.count,
                                       actualStringLength: &length,
                                       unicodeString: &chars)
        guard length > 0 else { return false }
        let typed = String(utf16CodeUnits: chars, count: length)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return !typed.isEmpty && typed.uppercased() == label.uppercased()
    }

    private func modifiersMatch(event: CGEvent,
                                allowingExtraShift: Bool,
                                tolerating extra: GlobalShortcutModifiers = []) -> Bool {
        var actual = GlobalShortcutModifiers(cgFlags: event.flags)
        guard actual.intersection(modifiers) == modifiers else { return false }
        actual.subtract(extra.subtracting(modifiers))
        if allowingExtraShift, !modifiers.contains(.shift) {
            return actual.subtracting(.shift) == modifiers
        }
        return actual == modifiers
    }

    func requiredModifiersHeld(in flags: CGEventFlags) -> Bool {
        let actual = GlobalShortcutModifiers(cgFlags: flags)
        return actual.intersection(modifiers) == modifiers
    }

    func requiredModifiersHeld(in flags: NSEvent.ModifierFlags) -> Bool {
        let actual = GlobalShortcutModifiers(eventFlags: flags)
        return actual.intersection(modifiers) == modifiers
    }

    var shiftIsNavigationModifier: Bool {
        !modifiers.contains(.shift)
    }

    private var keyLabel: String? {
        switch Int(keyCode) {
        case kVK_Tab: return "Tab"
        case kVK_Space: return "Space"
        case kVK_Return: return "Return"
        case kVK_Escape: return "Esc"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        // Editing and navigation keys. They print as the caps the keyboard
        // itself carries, the same way the arrows above do: spelling them out
        // ("Page Down") would overflow the shortcut field on a full keyboard
        // combination, and these caps are what every menu on this system shows.
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Home: return "↖"
        case kVK_End: return "↘"
        case kVK_PageUp: return "⇞"
        case kVK_PageDown: return "⇟"
        case kVK_ANSI_KeypadEnter: return "⌤"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        // The upper function keys exist on full and external keyboards and are
        // rarely claimed by anything else, which makes them good shortcuts.
        case kVK_F13: return "F13"
        case kVK_F14: return "F14"
        case kVK_F15: return "F15"
        case kVK_F16: return "F16"
        case kVK_F17: return "F17"
        case kVK_F18: return "F18"
        case kVK_F19: return "F19"
        case kVK_F20: return "F20"
        default:
            if let label = Self.layoutKeyLabel(for: keyCode,
                                               usesCommand: modifiers.contains(.command)) {
                return label
            }
            return Self.fallbackAnsiKeyLabel(for: keyCode)
        }
    }

    private static func fallbackAnsiKeyLabel(for keyCode: Int64) -> String? {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Grave: return "`"
        case kVK_ISO_Section: return "§"
        default: return nil
        }
    }

    /// The character the current keyboard layout prints for a key, uppercased,
    /// so keys the static table does not know (ISO and JIS extras) still get a
    /// real cap. Returns nil for anything unprintable, keeping those invalid.
    ///
    /// `usesCommand` picks which of the layout's two tables to read, because a
    /// keycap is a promise about a whole combination, not about the key alone.
    /// macOS resolves a Command combination through the layout's Command
    /// table, and the two tables disagree on every layout that types a
    /// non-Latin script: on Russian and on Greek the key at keycode 12 types
    /// something else bare and still answers Command-Q, Simplified Pinyin's
    /// semicolon key types a full-width semicolon bare and a plain one under
    /// Command, and DVORAK-QWERTYCMD exists for nothing but this difference.
    /// Reading the bare table for a Command shortcut prints a cap the user
    /// cannot press. Combinations without Command keep the bare table, which
    /// is what they actually fire on.
    ///
    /// `usesShift` reads the shifted table instead: what the key types with
    /// Shift held, which is how AZERTY reaches its digits. Caps never show
    /// it, since a shortcut prints the bare cap beside ⇧, so only callers
    /// asking what a press produced pass it.
    ///
    /// Answered from the cache: deriving a label asks Text Input Services,
    /// which traps the process off the main thread, and the Switcher's tap
    /// asks for one on every key from its own (issue #578).
    static func layoutKeyLabel(for keyCode: Int64, usesCommand: Bool,
                               usesShift: Bool = false, capsLockOn: Bool = false) -> String? {
        let cacheKey = LayoutLabelKey(keyCode: keyCode, usesCommand: usesCommand,
                                      usesShift: usesShift, capsLockOn: capsLockOn)
        if let cached = (layoutLabelLock.withLock { layoutLabels[cacheKey] }) {
            return cached
        }
        if Thread.isMainThread {
            let label = derivedLayoutKeyLabel(for: keyCode, usesCommand: usesCommand,
                                              usesShift: usesShift, capsLockOn: capsLockOn)
            layoutLabelLock.withLock { layoutLabels[cacheKey] = label }
            return label
        }
        return nil
    }

    /// The key that types `letter` with Command on the current keyboard, the
    /// one a synthesized Command shortcut has to press for an app to read
    /// that letter. The QWERTY V key is ⌘K on Dvorak and ⌘C on Turkish F
    /// (issue #4683). `ansiKeyCode`, the QWERTY position, stands in when no
    /// key types the letter under Command or the layout is not known yet.
    /// Answered from the layout cache, so any thread may ask.
    static func commandKeyCode(
        typing letter: String,
        ansiKeyCode: Int64,
        label: (Int64) -> String? = { GlobalShortcut.layoutKeyLabel(for: $0, usesCommand: true) }
    ) -> Int64 {
        if label(ansiKeyCode) == letter { return ansiKeyCode }
        return (Int64(0)...127).first { label($0) == letter } ?? ansiKeyCode
    }

    /// The key a synthesized paste presses with Command.
    static var pasteKeyCode: CGKeyCode {
        CGKeyCode(commandKeyCode(typing: "V", ansiKeyCode: Int64(kVK_ANSI_V)))
    }

    private struct LayoutLabelKey: Hashable {
        let keyCode: Int64
        let usesCommand: Bool
        let usesShift: Bool
        let capsLockOn: Bool
    }

    private static let layoutLabelLock = NSLock()
    private static var layoutLabels: [LayoutLabelKey: String] = [:]
    private static var keyboardLayoutObserver: AnyObject?
    static let keyboardLayoutDidChange = Notification.Name("VorssaintShortcutKeyboardLayoutDidChange")

    /// Starts observing system keyboard layout changes so the keycap cache stays
    /// current across layout switches. Safe to call multiple times.
    static func startObservingKeyboardLayout() {
        refreshLayoutLabels()
        guard keyboardLayoutObserver == nil else { return }
        keyboardLayoutObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { _ in refreshLayoutLabels() }
    }

    /// Fills the cache before the Switcher's tap starts, after layout changes,
    /// or when simulating a specific keyboard layout in tests.
    static func refreshLayoutLabels(layoutData: Data? = currentLayoutData()) {
        defer { NotificationCenter.default.post(name: keyboardLayoutDidChange, object: nil) }
        guard let layoutData else {
            layoutLabelLock.withLock { layoutLabels.removeAll() }
            return
        }
        var labels: [LayoutLabelKey: String] = [:]
        for keyCode in UInt16(0)...127 {
            for usesCommand in [false, true] {
                for usesShift in [false, true] {
                    for capsLockOn in [false, true] {
                        if let label = derivedLayoutKeyLabel(for: keyCode,
                                                             layoutData: layoutData,
                                                             usesCommand: usesCommand,
                                                             usesShift: usesShift,
                                                             capsLockOn: capsLockOn) {
                            labels[LayoutLabelKey(keyCode: Int64(keyCode),
                                                  usesCommand: usesCommand,
                                                  usesShift: usesShift,
                                                  capsLockOn: capsLockOn)] = label
                        }
                    }
                }
            }
        }
        layoutLabelLock.withLock { layoutLabels = labels }
    }

    private static func derivedLayoutKeyLabel(for keyCode: Int64,
                                              usesCommand: Bool,
                                              usesShift: Bool, capsLockOn: Bool) -> String? {
        guard let code = UInt16(exactly: keyCode),
              let layoutData = currentLayoutData()
        else { return nil }
        return derivedLayoutKeyLabel(for: code, layoutData: layoutData,
                                     usesCommand: usesCommand, usesShift: usesShift,
                                     capsLockOn: capsLockOn)
    }

    /// The layout the keycaps are read from. An input method answers the
    /// current-layout call with the companion layout it types through, and
    /// Pinyin's turns ; , . [ ] \ ` into ；，。【】、· — what the method produces,
    /// not what the keyboard says, and it moves with the method rather than
    /// with the hardware. The ASCII capable layout under a method is the
    /// physical keyboard, so the caps stay put. A plain layout is still asked
    /// directly, which keeps AZERTY, QWERTZ and the non-Latin layouts showing
    /// their own keys (issue #1047).
    private static func currentLayoutData() -> Data? {
        guard Thread.isMainThread else { return nil }
        let source = inputMethodIsActive
            ? TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()
            : TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
        guard let source,
              let layoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        return Unmanaged<CFData>.fromOpaque(layoutData).takeUnretainedValue() as Data
    }

    private static var inputMethodIsActive: Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let type = TISGetInputSourceProperty(source, kTISPropertyInputSourceType)
        else { return false }
        let value = Unmanaged<CFString>.fromOpaque(type).takeUnretainedValue() as String
        return value != (kTISTypeKeyboardLayout as String)
    }

    private static func derivedLayoutKeyLabel(for code: UInt16,
                                              layoutData: Data,
                                              usesCommand: Bool,
                                              usesShift: Bool, capsLockOn: Bool) -> String? {
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        // UCKeyTranslate wants the modifier state already shifted down out of
        // the Carbon event's high byte.
        let modifierState = (usesCommand ? UInt32((cmdKey >> 8) & 0xFF) : 0)
            | (usesShift ? UInt32((shiftKey >> 8) & 0xFF) : 0)
            | (capsLockOn ? UInt32((alphaLock >> 8) & 0xFF) : 0)
        let status = layoutData.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> OSStatus in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress
            else { return OSStatus(paramErr) }
            return UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), modifierState,
                                  UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                  &deadKeyState, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let label = String(utf16CodeUnits: chars, count: length)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard label.count == 1,
              let scalar = label.unicodeScalars.first,
              !CharacterSet.controlCharacters.contains(scalar)
        else { return nil }
        return label.uppercased()
    }
}

/// The sentence under a listening shortcut field. Built in one place so every
/// shortcut surface says the same thing, and so it only promises that Delete
/// clears where Delete can actually take the shortcut off.
enum ShortcutRecordingCaption {
    static func text(_ strings: Strings, canClear: Bool) -> String {
        let parts = canClear
            ? [strings.shortcutRecording, strings.shortcutEscapeHint, strings.shortcutDeleteHint]
            : [strings.shortcutRecording, strings.shortcutEscapeHint]
        return parts.joined(separator: " ")
    }
}

enum GlobalShortcutRole: CaseIterable, Identifiable {
    case keepAwake
    case shelf
    case switcher
    case switcherWindow
    case switcherAllWindows
    case clipboard
    case soundOutputSwitcher
    case pastePlain
    case finderRename
    case colorPicker
    case screenOCR
    case screenQR
    case micMute
    case quitAll
    case quitAllExceptFront
    case quickLauncher
    case screenshot
    case screenshotScrolling
    case screenshotFullScreen
    case screenshotLastCapture
    case screenshotUpload
    case recentCaptures
    case screenshotClipboard
    case cameraPreview
    case radialMenu
    case scratchpad
    case snippetLibrary
    case commandBar
    case commandBarEmoji
    case screenRecorder
    case displayBrightnessDecrease
    case displayBrightnessIncrease
    case keyboardBrightnessDecrease
    case keyboardBrightnessIncrease
    case pointerNextDisplay
    case notch
    case dictation

    var id: String { storageKey }

    var storageKey: String {
        switch self {
        case .keepAwake: return DefaultsKey.keepAwakeShortcut
        case .shelf: return DefaultsKey.shelfShortcut
        case .switcher: return DefaultsKey.switcherShortcut
        case .switcherWindow: return DefaultsKey.switcherWindowShortcut
        case .switcherAllWindows: return DefaultsKey.switcherAllWindowsShortcut
        case .clipboard: return DefaultsKey.clipboardHistoryShortcut
        case .soundOutputSwitcher: return DefaultsKey.soundOutputSwitcherShortcut
        case .pastePlain: return DefaultsKey.pastePlainShortcut
        case .finderRename: return DefaultsKey.finderRenameShortcut
        case .colorPicker: return DefaultsKey.colorPickerShortcut
        case .screenOCR: return DefaultsKey.screenOCRShortcut
        case .screenQR: return DefaultsKey.screenQRShortcut
        case .micMute: return DefaultsKey.micMuteShortcut
        case .quitAll: return DefaultsKey.quitAppsShortcut
        case .quitAllExceptFront: return DefaultsKey.quitAppsExceptFrontShortcut
        case .quickLauncher: return DefaultsKey.quickLauncherShortcut
        case .screenshotScrolling: return DefaultsKey.screenshotScrollingShortcut
        case .screenshot: return DefaultsKey.screenshotShortcut
        case .screenshotFullScreen: return DefaultsKey.screenshotFullScreenShortcut
        case .screenshotLastCapture: return DefaultsKey.screenshotLastCaptureShortcut
        case .screenshotUpload: return DefaultsKey.screenshotUploadShortcut
        case .recentCaptures: return DefaultsKey.recentCapturesShortcut
        case .screenshotClipboard: return DefaultsKey.screenshotClipboardShortcut
        case .cameraPreview: return DefaultsKey.cameraPreviewShortcut
        case .radialMenu: return DefaultsKey.radialMenuShortcut
        case .scratchpad: return DefaultsKey.scratchpadShortcut
        case .snippetLibrary: return DefaultsKey.snippetLibraryShortcut
        case .commandBar: return DefaultsKey.commandBarShortcut
        case .commandBarEmoji: return DefaultsKey.commandBarEmojiShortcut
        case .screenRecorder: return DefaultsKey.recorderShortcut
        case .displayBrightnessDecrease: return DefaultsKey.displayBrightnessDecreaseShortcut
        case .displayBrightnessIncrease: return DefaultsKey.displayBrightnessIncreaseShortcut
        case .keyboardBrightnessDecrease: return DefaultsKey.keyboardBrightnessDecreaseShortcut
        case .keyboardBrightnessIncrease: return DefaultsKey.keyboardBrightnessIncreaseShortcut
        case .pointerNextDisplay: return DefaultsKey.pointerDisplayShortcut
        case .notch: return DefaultsKey.notchShortcut
        case .dictation: return DefaultsKey.dictationShortcut
        }
    }

    var defaultShortcut: GlobalShortcut {
        switch self {
        case .keepAwake: return .keepAwakeDefault
        case .shelf: return .shelfDefault
        case .switcher: return .switcherDefault
        case .switcherWindow: return .switcherWindowDefault
        case .switcherAllWindows: return .switcherAllWindowsDefault
        case .clipboard: return .clipboardDefault
        case .soundOutputSwitcher: return .soundOutputSwitcherDefault
        case .pastePlain: return .pastePlainDefault
        case .finderRename: return .finderRenameDefault
        case .colorPicker: return .colorPickerDefault
        case .screenOCR: return .screenOCRDefault
        case .screenQR: return .screenQRDefault
        case .micMute: return .micMuteDefault
        case .quitAll: return .quitAllDefault
        case .quitAllExceptFront: return .quitAllExceptFrontDefault
        case .quickLauncher: return .quickLauncherDefault
        case .screenshotScrolling: return .screenshotScrollingDefault
        case .screenshot: return .screenshotDefault
        case .screenshotFullScreen: return .screenshotFullScreenDefault
        case .screenshotLastCapture: return .screenshotLastCaptureDefault
        case .screenshotUpload: return .screenshotUploadDefault
        case .recentCaptures: return .recentCapturesDefault
        case .screenshotClipboard: return .screenshotClipboardDefault
        case .cameraPreview: return .cameraPreviewDefault
        case .radialMenu: return .radialMenuDefault
        case .scratchpad: return .scratchpadDefault
        case .snippetLibrary: return .snippetLibraryDefault
        case .commandBar: return .commandBarDefault
        case .commandBarEmoji: return .commandBarEmojiDefault
        case .screenRecorder: return .screenRecorderDefault
        case .displayBrightnessDecrease: return .displayBrightnessDecreaseDefault
        case .displayBrightnessIncrease: return .displayBrightnessIncreaseDefault
        case .keyboardBrightnessDecrease: return .keyboardBrightnessDecreaseDefault
        case .keyboardBrightnessIncrease: return .keyboardBrightnessIncreaseDefault
        case .pointerNextDisplay: return .pointerNextDisplayDefault
        case .notch: return .notchDefault
        case .dictation: return .dictationDefault
        }
    }

    var savedShortcut: GlobalShortcut {
        GlobalShortcut.saved(for: storageKey, fallback: defaultShortcut)
    }

    static let clearedShortcutStorageValue = "none"

    var supportsClearing: Bool { self == .keepAwake || self == .snippetLibrary }

    /// Dictation listens beside the app's other shortcuts instead of claiming
    /// a key: it may record a modifier on its own, and a combination another
    /// shortcut already uses is saved with a warning instead of refused.
    var allowsModifierKeyTrigger: Bool { self == .dictation }
    var allowsSharedShortcut: Bool { self == .dictation }

    func assignedShortcut(storedValue: (String) -> String? = { UserDefaults.standard.string(forKey: $0) })
        -> GlobalShortcut? {
        let raw = storedValue(storageKey)
        if supportsClearing && raw == Self.clearedShortcutStorageValue { return nil }
        if let parsed = raw.flatMap(GlobalShortcut.init(storageValue:)),
           allowsModifierKeyTrigger || !parsed.isModifierKeyTrigger {
            return parsed
        }
        return defaultShortcut
    }

    /// The switcher's event tap can handle its native combinations without
    /// changing the system takeover setting. Other system actions stay reserved.
    /// The emoji grid's default key is the system picker's own ⌃⌘Space, but it
    /// is not pre-permitted: taking the picker's key over is an offer the
    /// person must accept, so until the claim is held the combination stays
    /// macOS's and the recorder asks. Permitted ids name shortcuts a feature
    /// answers without any take-over at all, which the picker's key is not.
    var permittedSystemShortcutIDs: Set<Int32> {
        switch self {
        case .switcher:
            return [SwitcherNativeSymbolicHotKey.commandTab.rawValue,
                    SwitcherNativeSymbolicHotKey.commandShiftTab.rawValue]
        case .switcherWindow:
            return [SwitcherNativeSymbolicHotKey.nextWindow.rawValue,
                    SwitcherNativeSymbolicHotKey.previousWindow.rawValue]
        case .switcherAllWindows:
            return SwitcherNativeSymbolicHotKey.ids
        default:
            return []
        }
    }

    func title(_ strings: Strings) -> String {
        switch self {
        case .keepAwake: return strings.keepAwakeTitle
        case .shelf: return strings.shelfName
        case .switcher: return strings.switcherShortcutHintApps
        case .switcherWindow: return strings.switcherShortcutHintWindows
        case .switcherAllWindows: return FeatureStrings.switcherShortcuts(L10n.shared.language).allWindows
        case .clipboard: return FeatureStrings.clipboard(L10n.shared.language).title
        case .soundOutputSwitcher: return strings.soundOutputSwitcherTitle
        case .pastePlain: return strings.pastePlainName
        case .finderRename: return FeatureStrings.finderRename(L10n.shared.language).hubTitle
        case .colorPicker: return strings.colorPickerName
        case .screenOCR: return strings.ocrName
        case .screenQR: return strings.qrScanName
        case .micMute: return strings.micMuteName
        case .quitAll: return FeatureStrings.quickToggles(L10n.shared.language).quitAllTitle
        case .quitAllExceptFront:
            return FeatureStrings.quickToggles(L10n.shared.language).quitOthersTitle
        case .quickLauncher: return strings.launcherName
        case .screenshot:
            return FeatureStrings.screenshot(L10n.shared.language).pageTitle
        case .screenshotScrolling:
            return FeatureStrings.screenshot(L10n.shared.language).scrollingCaptureTitle
        case .screenshotFullScreen:
            return FeatureStrings.screenshot(L10n.shared.language).fullScreenShortcutTitle
        case .screenshotUpload:
            return FeatureStrings.screenshot(L10n.shared.language).uploadLastCapture
        case .screenshotLastCapture:
            return FeatureStrings.screenshot(L10n.shared.language).editLastCapture
        case .recentCaptures:
            return FeatureStrings.recentCaptures(L10n.shared.language).title
        case .screenshotClipboard:
            return FeatureStrings.screenshot(L10n.shared.language).editClipboardImage
        case .cameraPreview: return FeatureStrings.cameraPreview(L10n.shared.language).pageTitle
        case .radialMenu: return FeatureStrings.radialMenu(L10n.shared.language).pageTitle
        case .scratchpad: return FeatureStrings.scratchpad(L10n.shared.language).pageTitle
        case .snippetLibrary: return FeatureStrings.snippets(L10n.shared.language).libraryTitle
        case .commandBar: return FeatureStrings.commandBar(L10n.shared.language).pageTitle
        case .commandBarEmoji: return FeatureStrings.commandBar(L10n.shared.language).sourceEmoji
        case .screenRecorder: return FeatureStrings.recorder(L10n.shared.language).pageTitle
        case .displayBrightnessDecrease:
            return FeatureStrings.brightness(L10n.shared.language).displayBrightnessDecrease
        case .displayBrightnessIncrease:
            return FeatureStrings.brightness(L10n.shared.language).displayBrightnessIncrease
        case .keyboardBrightnessDecrease:
            return FeatureStrings.brightness(L10n.shared.language).keyboardBrightnessDecrease
        case .keyboardBrightnessIncrease:
            return FeatureStrings.brightness(L10n.shared.language).keyboardBrightnessIncrease
        case .pointerNextDisplay: return PointerDisplayStrings.localized(L10n.shared.language).title
        case .notch: return FeatureStrings.notch(L10n.shared.language).title
        case .dictation: return FeatureStrings.dictation(L10n.shared.language).pageTitle
        }
    }

    static func conflict(for shortcut: GlobalShortcut,
                         excluding role: GlobalShortcutRole?,
                         isOn: (String) -> Bool = { UserDefaults.standard.bool(forKey: $0) },
                         isAvailable: (AppFeature) -> Bool = { $0.isAvailable },
                         includeInactive: Bool = false,
                         radialMenuShortcuts: () -> [GlobalShortcut] = { RadialMenuSupport.profileShortcuts() },
                         storedValue: (String) -> String? = { UserDefaults.standard.string(forKey: $0) })
        -> GlobalShortcutRole? {
        let candidates = includeInactive
            ? availableRoles(isAvailable: isAvailable)
            : activeRoles(isOn: isOn, isAvailable: isAvailable, storedValue: storedValue)
        return candidates.first { candidate in
            guard candidate != role else { return false }
            // The radial menu's role key only seeds the first wheel. Every
            // wheel registers its own combination, so those are the ones taken.
            if candidate == .radialMenu { return radialMenuShortcuts().contains(shortcut) }
            return candidate.assignedShortcut(storedValue: storedValue) == shortcut
        }
    }

    /// The defaults keys that must ALL be true for this role's shortcut to be
    /// registered. Some shortcuts gate on their own toggle, some follow the
    /// feature switch, and the clipboard needs both the feature and its
    /// shortcut toggle.
    var requiredEnableKeys: [String] {
        switch self {
        case .keepAwake: return [DefaultsKey.hotkeyEnabled]
        case .shelf: return [DefaultsKey.shelfEnabled, DefaultsKey.shelfShortcutEnabled]
        case .switcher, .switcherWindow: return [DefaultsKey.switcherEnabled]
        case .switcherAllWindows:
            return [DefaultsKey.switcherEnabled, DefaultsKey.switcherAllWindowsShortcutEnabled]
        case .clipboard: return [DefaultsKey.clipboardHistoryEnabled,
                                 DefaultsKey.clipboardHistoryShortcutEnabled]
        case .soundOutputSwitcher: return [DefaultsKey.soundOutputSwitcherEnabled]
        case .pastePlain: return [DefaultsKey.pastePlainEnabled]
        case .finderRename: return [DefaultsKey.finderRenameEnabled]
        case .colorPicker: return [DefaultsKey.colorPickerShortcutEnabled]
        case .screenOCR: return [DefaultsKey.screenOCRShortcutEnabled]
        case .screenQR: return [DefaultsKey.screenQRShortcutEnabled]
        case .micMute: return [DefaultsKey.micMuteShortcutEnabled]
        case .quitAll: return [DefaultsKey.quitAppsShortcutEnabled]
        case .quitAllExceptFront: return [DefaultsKey.quitAppsExceptFrontShortcutEnabled]
        case .quickLauncher: return [DefaultsKey.quickLauncherShortcutEnabled]
        case .screenshotScrolling: return [DefaultsKey.screenshotScrollingShortcutEnabled]
        case .screenshot: return [DefaultsKey.screenshotShortcutEnabled]
        case .screenshotFullScreen: return [DefaultsKey.screenshotFullScreenShortcutEnabled]
        case .screenshotLastCapture: return [DefaultsKey.screenshotLastCaptureShortcutEnabled]
        case .screenshotUpload: return [DefaultsKey.screenshotUploadShortcutEnabled, DefaultsKey.screenshotSharingEnabled]
        case .recentCaptures: return [DefaultsKey.recentCapturesShortcutEnabled]
        case .screenshotClipboard: return [DefaultsKey.screenshotClipboardShortcutEnabled]
        case .cameraPreview: return [DefaultsKey.cameraPreviewShortcutEnabled]
        case .radialMenu: return [DefaultsKey.radialMenuEnabled]
        case .scratchpad: return [DefaultsKey.scratchpadShortcutEnabled]
        case .snippetLibrary: return [DefaultsKey.snippetLibraryEnabled]
        case .commandBar: return [DefaultsKey.commandBarShortcutEnabled]
        case .commandBarEmoji: return [DefaultsKey.commandBarEmojiShortcutEnabled]
        case .screenRecorder: return [DefaultsKey.recorderShortcutEnabled]
        case .displayBrightnessDecrease, .displayBrightnessIncrease:
            return [DefaultsKey.brightnessControlEnabled, DefaultsKey.displayBrightnessShortcutsEnabled]
        case .keyboardBrightnessDecrease, .keyboardBrightnessIncrease:
            return [DefaultsKey.keyboardBrightnessShortcutsEnabled]
        case .pointerNextDisplay: return [DefaultsKey.pointerDisplayEnabled]
        case .notch: return [DefaultsKey.notchEnabled, DefaultsKey.notchShortcutEnabled]
        case .dictation: return [DefaultsKey.dictationEnabled]
        }
    }

    /// The hub feature behind each shortcut; a feature switched off in the
    /// hub takes its shortcut off the overview page (the hotkey itself is
    /// already dead through the service's own availability guard).
    var feature: AppFeature {
        switch self {
        case .keepAwake: return .keepAwake
        case .shelf: return .shelf
        case .switcher, .switcherWindow, .switcherAllWindows: return .switcher
        case .clipboard: return .clipboardHistory
        case .soundOutputSwitcher: return .soundOutputSwitcher
        case .pastePlain: return .pastePlain
        case .finderRename: return .finderRename
        case .colorPicker: return .colorPicker
        case .screenOCR, .screenQR: return .screenOCR
        case .micMute: return .micMute
        case .quitAll, .quitAllExceptFront: return .quitApps
        case .quickLauncher: return .quickLauncher
        case .screenshot, .screenshotScrolling, .screenshotFullScreen, .screenshotLastCapture, .recentCaptures,
             .screenshotClipboard, .screenshotUpload:
            return .screenshot
        case .cameraPreview: return .cameraPreview
        case .radialMenu: return .radialMenu
        case .scratchpad: return .scratchpad
        case .snippetLibrary: return .textSnippets
        case .commandBar: return .commandBar
        case .commandBarEmoji: return .commandBar
        case .screenRecorder: return .screenRecorder
        case .displayBrightnessDecrease, .displayBrightnessIncrease: return .brightness
        case .keyboardBrightnessDecrease, .keyboardBrightnessIncrease: return .brightness
        case .pointerNextDisplay: return .windowLayout
        case .notch: return .notch
        case .dictation: return .dictation
        }
    }

    /// Keyboard-backlight shortcuts belong with keyboard controls in the
    /// editor, while their implementation remains part of the brightness
    /// service and follows that feature's availability.
    var group: FeatureGroup {
        switch self {
        case .keyboardBrightnessDecrease, .keyboardBrightnessIncrease: return .mouseKeyboard
        default: return feature.group
        }
    }

    /// Whether a claim ever reaches `SystemShortcutTakeover` for this key, and
    /// so whether the recorder may offer to take a macOS shortcut over. The
    /// switcher suppresses its keys through its own take-over toggle rather
    /// than a claim, and the radial menu's role key is only a migration seed —
    /// the live shortcuts are the per-profile ones. A row that cannot keep the
    /// promise refuses the combination instead of making it.
    var supportsTakeOver: Bool {
        switch self {
        case .switcher, .switcherWindow, .switcherAllWindows, .radialMenu: return false
        default: return true
        }
    }

    var isKeyboardBrightness: Bool {
        self == .keyboardBrightnessDecrease || self == .keyboardBrightnessIncrease
    }

    /// Capture roles normally follow their own tool. Shared capture history
    /// stays available while either kind of capture that fills it is installed.
    var availabilityFeatures: [AppFeature] {
        switch self {
        case .recentCaptures: return [.screenshot, .screenRecorder]
        default: return [feature]
        }
    }

    func isAvailable(using isAvailable: (AppFeature) -> Bool) -> Bool {
        availabilityFeatures.contains(where: isAvailable)
    }

    /// The features whose own shortcuts have to go quiet while the user is
    /// recording a new one, or the combination being typed fires the feature
    /// instead of landing in the field. Derived from the roles, so a shortcut
    /// added later is covered the day its role is added. Re-registering is a
    /// plain `FeatureRuntime.sync` of this same list.
    static var featuresToSilenceWhileRecording: [AppFeature] {
        var seen: Set<AppFeature> = []
        var features = allCases.compactMap { seen.insert($0.feature).inserted ? $0.feature : nil }
        // Window layout keeps one shortcut per action instead of a role, so it
        // is the one holder of global keys the list above cannot reach.
        if seen.insert(.windowLayout).inserted { features.append(.windowLayout) }
        return features
    }

    /// Roles whose shortcut is live given a defaults reader, for the keyboard
    /// shortcuts overview page. Injected readers so the harness can test the
    /// gating without touching real defaults.
    static func activeRoles(isOn: (String) -> Bool,
                            isAvailable: (AppFeature) -> Bool = { _ in true },
                            storedValue: (String) -> String? = { UserDefaults.standard.string(forKey: $0) })
        -> [GlobalShortcutRole] {
        allCases.filter { role in
            role.isAvailable(using: isAvailable) && role.isActive(isOn: isOn, storedValue: storedValue)
        }
    }

    func isActive(isOn: (String) -> Bool = { UserDefaults.standard.bool(forKey: $0) },
                  storedValue: (String) -> String? = { UserDefaults.standard.string(forKey: $0) }) -> Bool {
        guard requiredEnableKeys.allSatisfy(isOn), assignedShortcut(storedValue: storedValue) != nil else { return false }
        guard self == .commandBarEmoji else { return true }
        return CommandBarPreferences.isEnabled(.emoji, disabledRaw: storedValue(DefaultsKey.commandBarDisabledSources) ?? "")
    }

    /// Every shortcut belonging to an installed feature, including choices
    /// that are currently switched off but can still be edited and kept for
    /// later on the central shortcuts page.
    static func availableRoles(isAvailable: (AppFeature) -> Bool = { $0.isAvailable })
        -> [GlobalShortcutRole] {
        allCases.filter { $0.isAvailable(using: isAvailable) }
    }

    /// The features whose shortcuts share one Screen capture group on the
    /// central shortcuts page.
    static let captureFeatures: [AppFeature] =
        [.screenshot, .screenRecorder, .screenOCR, .colorPicker]

    /// Chooser tools first, in chooser order, then shared history and screenshot extras.
    static let captureDisplayOrder: [GlobalShortcutRole] = [
        .screenshot, .screenRecorder, .screenOCR, .screenQR, .colorPicker, .screenshotScrolling,
        .recentCaptures, .screenshotFullScreen, .screenshotLastCapture, .screenshotClipboard, .screenshotUpload,
    ]

    /// The given roles narrowed to the capture group, in display order. The
    /// order list only sorts, so an unlisted role lands at the end instead of
    /// vanishing.
    static func captureRoles(in roles: [GlobalShortcutRole]) -> [GlobalShortcutRole] {
        roles.filter { captureFeatures.contains($0.feature) }
            .enumerated()
            .sorted { lhs, rhs in
                (captureDisplayOrder.firstIndex(of: lhs.element) ?? .max, lhs.offset)
                    < (captureDisplayOrder.firstIndex(of: rhs.element) ?? .max, rhs.offset)
            }
            .map(\.element)
    }
}

/// macOS answers its own shortcuts before an application hotkey ever sees the
/// key, and it does not consume it, so a combination shared with the system
/// fires both: the system screenshot picker opens and the app's own capture
/// starts behind it. The system list is the only one that can be inspected —
/// hotkeys other applications register are not published anywhere — so this
/// catches the collisions it can and leaves the rest to the registration
/// failure the shortcut rows already report.
extension GlobalShortcut {
    /// The customised half of the system's shortcut list, as System Settings
    /// writes it. Only the fallback reads it; the live table is the authority.
    /// Read fresh every time: it can change while a shortcut field is open.
    static var systemSymbolicHotKeys: [String: Any]? {
        UserDefaults(suiteName: "com.apple.symbolichotkeys")?
            .dictionary(forKey: "AppleSymbolicHotKeys")
    }

    /// The WindowServer's live table is the authority: the preferences plist
    /// only lists entries the user has customised, so a factory key such as
    /// ⌘⇧4 is missing from it and used to pass here while macOS still answered
    /// it. The plist is the fallback when the private calls are unavailable,
    /// and also when they answer with an empty table: an empty read says
    /// nothing about what macOS answers, and treating it as all clear would
    /// quietly revive the bug this check exists to catch.
    var conflictsWithSystemShortcut: Bool {
        conflictsWithSystemShortcut(for: nil)
    }

    func conflictsWithSystemShortcut(for role: GlobalShortcutRole?) -> Bool {
        Self.conflictsWithSystemShortcut(self,
                                         liveEntries: SymbolicHotKeys.liveEntries(),
                                         symbolicHotKeys: Self.systemSymbolicHotKeys,
                                         role: role)
    }

    /// The decision behind `conflictsWithSystemShortcut`, with both sources
    /// injected so it can be tested without touching the WindowServer. The
    /// plist is read only when the live table is missing or empty.
    static func conflictsWithSystemShortcut(_ shortcut: GlobalShortcut,
                                            liveEntries: [LiveSystemShortcut]?,
                                            symbolicHotKeys: @autoclosure () -> [String: Any]?,
                                            role: GlobalShortcutRole? = nil) -> Bool {
        let permittedIDs = role?.permittedSystemShortcutIDs ?? []
        if let liveEntries, !liveEntries.isEmpty {
            return matchesLiveSystemShortcut(shortcut, entries: liveEntries.filter {
                !permittedIDs.contains($0.id)
            })
        }
        return matchesSystemShortcut(shortcut, symbolicHotKeys: symbolicHotKeys()?.filter {
            !permittedIDs.contains(Int32($0.key) ?? -1)
        })
    }

    /// Whether an enabled live entry uses exactly this combination. Rows with
    /// no key assigned never reach the snapshot, and a disabled row is not in
    /// anyone's way.
    static func matchesLiveSystemShortcut(_ shortcut: GlobalShortcut,
                                          entries: [LiveSystemShortcut]) -> Bool {
        guard shortcut.keyCode != Self.noKeyCode else { return false }
        return entries.contains {
            $0.enabled && $0.shortcut == shortcut
                && (!$0.requiresFunctionKey || shortcut.syntheticEventFlags.contains(.maskSecondaryFn))
        }
    }

    /// Whether an enabled system shortcut uses exactly this combination. Entries
    /// store `[character, key code, modifier mask]`, with the mask in
    /// `NSEvent.ModifierFlags` bits, and a disabled entry is not in anyone's
    /// way. Anything that does not parse is ignored rather than guessed at: a
    /// wrong match would refuse a combination the user can legitimately take.
    static func matchesSystemShortcut(_ shortcut: GlobalShortcut,
                                      symbolicHotKeys: [String: Any]?) -> Bool {
        guard let symbolicHotKeys else { return false }
        return symbolicHotKeys.values.contains { entry in
            guard let entry = entry as? [String: Any],
                  (entry["enabled"] as? NSNumber)?.boolValue == true,
                  let value = entry["value"] as? [String: Any],
                  (value["type"] as? String) == "standard",
                  let parameters = value["parameters"] as? [NSNumber],
                  parameters.count >= 3
            else { return false }
            let keyCode = parameters[1].int64Value
            guard keyCode == shortcut.keyCode, keyCode != Self.noKeyCode else { return false }
            let flags = NSEvent.ModifierFlags(rawValue: UInt(parameters[2].uintValue))
            return GlobalShortcutModifiers(eventFlags: flags) == shortcut.modifiers
                && (!flags.contains(.function) || shortcut.syntheticEventFlags.contains(.maskSecondaryFn))
        }
    }

    /// The placeholder a system entry carries when it has no key assigned.
    private static let noKeyCode: Int64 = 0xFFFF
}

/// Opt-in recording for held chords. A key press disqualifies the current
/// chord, so releasing modifiers after an invalid key cannot save a new trigger.
struct ModifierShortcutRecording {
    private var candidate: GlobalShortcutModifiers = []
    private var waitingForRelease = false

    mutating func keyPressed() {
        candidate = []
        waitingForRelease = true
    }

    mutating func flagsChanged(_ modifiers: GlobalShortcutModifiers,
                               hasUnsupportedModifier: Bool = false) -> GlobalShortcutModifiers? {
        if hasUnsupportedModifier {
            keyPressed()
            return nil
        }
        if modifiers.isEmpty {
            let captured = candidate
            candidate = []
            waitingForRelease = false
            return captured.isEmpty ? nil : captured
        }
        guard !waitingForRelease else { return nil }
        // Remember a chord that was actually held, never the union of keys
        // pressed at different times. Keep it while its keys are released.
        if modifiers.rawValue.nonzeroBitCount > candidate.rawValue.nonzeroBitCount {
            candidate = modifiers
        }
        return nil
    }
}

/// The right-hand modifiers a trigger can be, read from an event's flags. The
/// device bits say which side is down; the class bits say which modifiers are.
enum ModifierKeyTrigger {
    private static let masks: [Int64: (cls: UInt64, dev: UInt64)] = [
        Int64(kVK_RightCommand): (0x100000, 0x10), Int64(kVK_RightOption): (0x80000, 0x40),
        Int64(kVK_RightControl): (0x40000, 0x2000), Int64(kVK_RightShift): (0x20000, 0x4),
    ]
    /// Shift, Control, Option, Command and Fn.
    private static let anyClass: UInt64 = 0x20000 | 0x40000 | 0x80000 | 0x100000 | 0x800000
    /// Both sides of Shift, Control, Option and Command.
    private static let anyDevice: UInt64 = 0x207F

    static func supports(_ keyCode: Int64) -> Bool { masks[keyCode] != nil }

    static func isHeld(_ keyCode: Int64, flags: UInt64) -> Bool {
        masks[keyCode].map { flags & $0.dev != 0 } ?? false
    }

    /// The key is down and no other modifier is.
    static func isHeldAlone(_ keyCode: Int64, flags: UInt64) -> Bool {
        masks[keyCode].map { flags & anyDevice == $0.dev && flags & anyClass == $0.cls } ?? false
    }

    static func anyHeld(_ flags: UInt64) -> Bool { flags & anyClass != 0 }
}

/// Recording a lone modifier: it counts only if it went down and came back up
/// with nothing else pressed meanwhile.
struct ModifierKeyRecording {
    private var candidate: Int64?
    private var spoiled = false

    mutating func keyPressed() {
        candidate = nil
        spoiled = true
    }

    mutating func flagsChanged(keyCode: Int64, flags: UInt64) -> Int64? {
        guard ModifierKeyTrigger.anyHeld(flags) else {
            defer { candidate = nil; spoiled = false }
            return spoiled ? nil : candidate
        }
        if let candidate, ModifierKeyTrigger.isHeldAlone(candidate, flags: flags) { return nil }
        if !spoiled, candidate == nil, ModifierKeyTrigger.isHeldAlone(keyCode, flags: flags) {
            candidate = keyCode
        } else {
            candidate = nil
            spoiled = true
        }
        return nil
    }
}
