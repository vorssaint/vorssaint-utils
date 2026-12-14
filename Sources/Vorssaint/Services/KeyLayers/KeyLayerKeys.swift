// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// The keys Keyboard Layers knows about, by macOS virtual key code.
///
/// Function keys and the media row are deliberately absent: on a Mac the top
/// row switches between brightness, media and F1–F12 below the event tap, and
/// layering it is out of scope. A key outside this table can never be a layer
/// key, a mapped key or an output.
enum KeyLayerKeys {
    static let capsLock = UInt16(kVK_CapsLock)

    // MARK: - Classification

    private static let modifiers: Set<UInt16> = [
        UInt16(kVK_Command), UInt16(kVK_Shift), UInt16(kVK_Option), UInt16(kVK_Control),
        UInt16(kVK_RightCommand), UInt16(kVK_RightShift), UInt16(kVK_RightOption),
        UInt16(kVK_RightControl),
    ]

    /// The keys that can be layer keys, in the order the picker offers them;
    /// the first ones are what a new layer takes. All type nothing on their
    /// own, so holding one never delays typing. Typing keys (Space, letters)
    /// are deliberately not offered.
    static let layerKeyChoices: [UInt16] = [
        kVK_CapsLock, kVK_RightOption, kVK_RightCommand, kVK_RightControl, kVK_RightShift,
        kVK_Option, kVK_Command, kVK_Control, kVK_Shift,
        kVK_Escape, kVK_Help, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete,
        kVK_ANSI_KeypadClear, kVK_ISO_Section, kVK_JIS_Eisu, kVK_JIS_Kana,
    ].map(UInt16.init)

    private static let layerKeySet = Set(layerKeyChoices)

    /// The modifiers a layer can add, in the Super key page's order.
    static let modifierChoices: [(modifier: GlobalShortcutModifiers, symbol: String)] = [
        (.shift, "⇧"), (.control, "⌃"), (.option, "⌥"), (.command, "⌘"),
    ]

    static func isModifier(_ keyCode: UInt16) -> Bool { modifiers.contains(keyCode) }

    static func isLeftModifier(_ keyCode: UInt16) -> Bool {
        [UInt16(kVK_Command), UInt16(kVK_Shift), UInt16(kVK_Option), UInt16(kVK_Control)]
            .contains(keyCode)
    }

    static func canBeLayerKey(_ keyCode: UInt16) -> Bool { layerKeySet.contains(keyCode) }

    /// Keys a layer can give a meaning to. Modifiers stay themselves so held
    /// modifiers always merge into layer outputs.
    static func canBeMapped(_ keyCode: UInt16) -> Bool {
        names[keyCode] != nil && !isModifier(keyCode)
    }

    /// Modifiers are never outputs: a posted key-down with a modifier's code is
    /// not a flags change, so it would act as nothing. Output modifiers ride on
    /// the output key instead.
    static func canBeOutput(_ keyCode: UInt16) -> Bool {
        names[keyCode] != nil && keyCode != capsLock && !isModifier(keyCode)
    }

    static func scopesOverlap(_ a: LayerDeviceScope, _ b: LayerDeviceScope) -> Bool {
        a == b || a == .all || b == .all
    }

    // MARK: - Event flags

    private static let arrows: Set<UInt16> = [
        UInt16(kVK_LeftArrow), UInt16(kVK_RightArrow), UInt16(kVK_UpArrow), UInt16(kVK_DownArrow),
    ]
    private static let navigation: Set<UInt16> = [
        UInt16(kVK_Home), UInt16(kVK_End), UInt16(kVK_PageUp), UInt16(kVK_PageDown),
        UInt16(kVK_ForwardDelete), UInt16(kVK_Help),
    ]

    /// The flags a real press of `keyCode` carries. A hardware arrow arrives
    /// with Fn and numeric-pad set, and the other navigation keys with Fn;
    /// some text views read those, so a posted press carries them too.
    static func eventFlags(for keyCode: UInt16, modifiers: GlobalShortcutModifiers) -> CGEventFlags {
        var flags = modifiers.cgFlags
        if arrows.contains(keyCode) { flags.formUnion([.maskSecondaryFn, .maskNumericPad]) }
        if navigation.contains(keyCode) { flags.insert(.maskSecondaryFn) }
        return flags
    }

    // MARK: - USB HID usages (page 7)

    /// HID keyboard usage → macOS key code, for every key the feature knows.
    static let keyCodeForHIDUsage: [UInt8: UInt16] = {
        var table: [UInt8: UInt16] = [:]
        let letters: [Int] = [
            kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G,
            kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N,
            kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U,
            kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z,
        ]
        for (index, code) in letters.enumerated() { table[UInt8(0x04 + index)] = UInt16(code) }
        let digits: [Int] = [
            kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7,
            kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0,
        ]
        for (index, code) in digits.enumerated() { table[UInt8(0x1E + index)] = UInt16(code) }
        let rest: [(UInt8, Int)] = [
            (0x28, kVK_Return), (0x29, kVK_Escape), (0x2A, kVK_Delete), (0x2B, kVK_Tab),
            (0x2C, kVK_Space), (0x2D, kVK_ANSI_Minus), (0x2E, kVK_ANSI_Equal),
            (0x2F, kVK_ANSI_LeftBracket), (0x30, kVK_ANSI_RightBracket), (0x31, kVK_ANSI_Backslash),
            (0x32, kVK_ANSI_Backslash), (0x33, kVK_ANSI_Semicolon), (0x34, kVK_ANSI_Quote),
            (0x35, kVK_ANSI_Grave), (0x36, kVK_ANSI_Comma), (0x37, kVK_ANSI_Period),
            (0x38, kVK_ANSI_Slash), (0x39, kVK_CapsLock),
            (0x49, kVK_Help), (0x4A, kVK_Home), (0x4B, kVK_PageUp), (0x4C, kVK_ForwardDelete),
            (0x4D, kVK_End), (0x4E, kVK_PageDown), (0x4F, kVK_RightArrow), (0x50, kVK_LeftArrow),
            (0x51, kVK_DownArrow), (0x52, kVK_UpArrow),
            (0x53, kVK_ANSI_KeypadClear), (0x54, kVK_ANSI_KeypadDivide),
            (0x55, kVK_ANSI_KeypadMultiply), (0x56, kVK_ANSI_KeypadMinus),
            (0x57, kVK_ANSI_KeypadPlus), (0x58, kVK_ANSI_KeypadEnter), (0x59, kVK_ANSI_Keypad1),
            (0x5A, kVK_ANSI_Keypad2), (0x5B, kVK_ANSI_Keypad3), (0x5C, kVK_ANSI_Keypad4),
            (0x5D, kVK_ANSI_Keypad5), (0x5E, kVK_ANSI_Keypad6), (0x5F, kVK_ANSI_Keypad7),
            (0x60, kVK_ANSI_Keypad8), (0x61, kVK_ANSI_Keypad9), (0x62, kVK_ANSI_Keypad0),
            (0x63, kVK_ANSI_KeypadDecimal), (0x64, kVK_ISO_Section), (0x67, kVK_ANSI_KeypadEquals),
            (0x85, kVK_JIS_KeypadComma), (0x87, kVK_JIS_Underscore), (0x89, kVK_JIS_Yen),
            (0x90, kVK_JIS_Kana), (0x91, kVK_JIS_Eisu),
            (0xE0, kVK_Control), (0xE1, kVK_Shift), (0xE2, kVK_Option), (0xE3, kVK_Command),
            (0xE4, kVK_RightControl), (0xE5, kVK_RightShift), (0xE6, kVK_RightOption),
            (0xE7, kVK_RightCommand),
        ]
        for (usage, code) in rest { table[usage] = UInt16(code) }
        return table
    }()

    /// F1–F24 as HID usages. Recognised only so an importer can say why it
    /// skipped them.
    static func isFunctionKeyUsage(_ usage: UInt8) -> Bool {
        (0x3A...0x45).contains(usage) || (0x68...0x73).contains(usage)
    }

    // MARK: - Names

    /// Short legend and spoken name for every supported key.
    static let names: [UInt16: (legend: String, name: String)] = {
        var table: [UInt16: (String, String)] = [:]
        let letters: [(Int, String)] = [
            (kVK_ANSI_A, "A"), (kVK_ANSI_B, "B"), (kVK_ANSI_C, "C"), (kVK_ANSI_D, "D"),
            (kVK_ANSI_E, "E"), (kVK_ANSI_F, "F"), (kVK_ANSI_G, "G"), (kVK_ANSI_H, "H"),
            (kVK_ANSI_I, "I"), (kVK_ANSI_J, "J"), (kVK_ANSI_K, "K"), (kVK_ANSI_L, "L"),
            (kVK_ANSI_M, "M"), (kVK_ANSI_N, "N"), (kVK_ANSI_O, "O"), (kVK_ANSI_P, "P"),
            (kVK_ANSI_Q, "Q"), (kVK_ANSI_R, "R"), (kVK_ANSI_S, "S"), (kVK_ANSI_T, "T"),
            (kVK_ANSI_U, "U"), (kVK_ANSI_V, "V"), (kVK_ANSI_W, "W"), (kVK_ANSI_X, "X"),
            (kVK_ANSI_Y, "Y"), (kVK_ANSI_Z, "Z"),
            (kVK_ANSI_1, "1"), (kVK_ANSI_2, "2"), (kVK_ANSI_3, "3"), (kVK_ANSI_4, "4"),
            (kVK_ANSI_5, "5"), (kVK_ANSI_6, "6"), (kVK_ANSI_7, "7"), (kVK_ANSI_8, "8"),
            (kVK_ANSI_9, "9"), (kVK_ANSI_0, "0"),
            (kVK_ANSI_Minus, "-"), (kVK_ANSI_Equal, "="), (kVK_ANSI_LeftBracket, "["),
            (kVK_ANSI_RightBracket, "]"), (kVK_ANSI_Backslash, "\\"), (kVK_ANSI_Semicolon, ";"),
            (kVK_ANSI_Quote, "'"), (kVK_ANSI_Grave, "`"), (kVK_ANSI_Comma, ","),
            (kVK_ANSI_Period, "."), (kVK_ANSI_Slash, "/"), (kVK_ISO_Section, "§"),
            (kVK_JIS_Yen, "¥"), (kVK_JIS_Underscore, "_"),
        ]
        for (code, legend) in letters { table[UInt16(code)] = (legend, legend) }
        let named: [(Int, String, String)] = [
            (kVK_Return, "⏎", "Return"), (kVK_Escape, "esc", "Escape"),
            (kVK_Delete, "⌫", "Delete"), (kVK_Tab, "⇥", "Tab"), (kVK_Space, "␣", "Space"),
            (kVK_CapsLock, "⇪", "Caps Lock"), (kVK_Help, "ins", "Insert"),
            (kVK_Home, "↖", "Home"), (kVK_End, "↘", "End"), (kVK_PageUp, "⇞", "Page Up"),
            (kVK_PageDown, "⇟", "Page Down"), (kVK_ForwardDelete, "⌦", "Forward Delete"),
            (kVK_LeftArrow, "←", "Left Arrow"), (kVK_RightArrow, "→", "Right Arrow"),
            (kVK_UpArrow, "↑", "Up Arrow"), (kVK_DownArrow, "↓", "Down Arrow"),
            (kVK_ANSI_KeypadClear, "⌧", "Keypad Clear"), (kVK_ANSI_KeypadDivide, "÷", "Keypad /"),
            (kVK_ANSI_KeypadMultiply, "×", "Keypad *"), (kVK_ANSI_KeypadMinus, "−", "Keypad -"),
            (kVK_ANSI_KeypadPlus, "+", "Keypad +"), (kVK_ANSI_KeypadEnter, "⌤", "Keypad Enter"),
            (kVK_ANSI_Keypad0, "0", "Keypad 0"), (kVK_ANSI_Keypad1, "1", "Keypad 1"),
            (kVK_ANSI_Keypad2, "2", "Keypad 2"), (kVK_ANSI_Keypad3, "3", "Keypad 3"),
            (kVK_ANSI_Keypad4, "4", "Keypad 4"), (kVK_ANSI_Keypad5, "5", "Keypad 5"),
            (kVK_ANSI_Keypad6, "6", "Keypad 6"), (kVK_ANSI_Keypad7, "7", "Keypad 7"),
            (kVK_ANSI_Keypad8, "8", "Keypad 8"), (kVK_ANSI_Keypad9, "9", "Keypad 9"),
            (kVK_ANSI_KeypadDecimal, ".", "Keypad ."), (kVK_ANSI_KeypadEquals, "=", "Keypad ="),
            (kVK_JIS_KeypadComma, ",", "Keypad ,"), (kVK_JIS_Eisu, "英数", "Eisū"),
            (kVK_JIS_Kana, "かな", "Kana"),
            (kVK_Command, "⌘", "Left Command"), (kVK_Shift, "⇧", "Left Shift"),
            (kVK_Option, "⌥", "Left Option"), (kVK_Control, "⌃", "Left Control"),
            (kVK_RightCommand, "⌘", "Right Command"), (kVK_RightShift, "⇧", "Right Shift"),
            (kVK_RightOption, "⌥", "Right Option"), (kVK_RightControl, "⌃", "Right Control"),
        ]
        for (code, legend, name) in named { table[UInt16(code)] = (legend, name) }
        return table
    }()

    /// What printable keys show in an input source: `typed` answers what a key
    /// types with no modifiers. Keys with a symbol of their own (arrows,
    /// Return) keep it; blank or control-character answers are dropped, and
    /// letters show as capitals, as on a key cap.
    static func legendTable(typed: (UInt16) -> String?) -> [UInt16: String] {
        var table: [UInt16: String] = [:]
        for (keyCode, entry) in names where entry.legend == entry.name {
            guard let text = typed(keyCode),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty
            else { continue }
            table[keyCode] = text.uppercased()
        }
        return table
    }

    /// The legend for an output, modifiers first in macOS order: "⌃⌥⇧⌘".
    static func legend(for output: LayerOutput, translate: (UInt16) -> String? = { _ in nil }) -> String {
        switch output {
        case .blocked:
            return ""
        case .key(let keyCode, let modifiers, _):
            let key = names[keyCode].map { entry in
                entry.legend == entry.name ? (translate(keyCode) ?? entry.legend) : entry.legend
            } ?? "?"
            return modifiers.keyCaps.joined() + key
        }
    }
}
