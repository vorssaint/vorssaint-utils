// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import CoreGraphics

/// One key on the drawn keyboard, in key units (1 = a letter key).
struct LayerKeyCap: Equatable {
    let keyCode: UInt16
    let frame: CGRect
}

/// The three physical layouts Apple ships, as macOS reports the keyboard.
enum KeyboardLayoutKind: Equatable {
    case ansi, iso, jis

    /// The layout of the keyboard macOS last saw typing, which on a laptop is
    /// the built-in one.
    static func current() -> KeyboardLayoutKind {
        switch Int(KBGetLayoutType(Int16(LMGetKbdType()))) {
        case kKeyboardISO: return .iso
        case kKeyboardJIS: return .jis
        default: return .ansi
        }
    }
}

/// The MacBook keyboard below the function row, which layers leave alone.
enum KeyboardLayoutGeometry {
    static let width: CGFloat = 14.5
    static let height: CGFloat = 5

    static func macBook(_ kind: KeyboardLayoutKind) -> [LayerKeyCap] {
        switch kind {
        case .ansi: return macBookANSI
        case .iso: return macBookISO
        case .jis: return macBookJIS
        }
    }

    private static func rows(_ rows: [(CGFloat, [(Int, CGFloat)])]) -> [LayerKeyCap] {
        var caps: [LayerKeyCap] = []
        for (y, keys) in rows {
            var x: CGFloat = 0
            for (code, width) in keys {
                if code >= 0 {
                    caps.append(LayerKeyCap(keyCode: UInt16(code), frame: CGRect(x: x, y: y, width: width, height: 1)))
                }
                x += width
            }
        }
        return caps
    }

    private static let arrows: [LayerKeyCap] = [
        LayerKeyCap(keyCode: UInt16(kVK_LeftArrow), frame: CGRect(x: 11.5, y: 4.5, width: 1, height: 0.5)),
        LayerKeyCap(keyCode: UInt16(kVK_UpArrow), frame: CGRect(x: 12.5, y: 4, width: 1, height: 0.5)),
        LayerKeyCap(keyCode: UInt16(kVK_DownArrow), frame: CGRect(x: 12.5, y: 4.5, width: 1, height: 0.5)),
        LayerKeyCap(keyCode: UInt16(kVK_RightArrow), frame: CGRect(x: 13.5, y: 4.5, width: 1, height: 0.5)),
    ]

    private static let letterRow1: [(Int, CGFloat)] = [
        (kVK_ANSI_Q, 1), (kVK_ANSI_W, 1), (kVK_ANSI_E, 1), (kVK_ANSI_R, 1), (kVK_ANSI_T, 1), (kVK_ANSI_Y, 1),
        (kVK_ANSI_U, 1), (kVK_ANSI_I, 1), (kVK_ANSI_O, 1), (kVK_ANSI_P, 1),
        (kVK_ANSI_LeftBracket, 1), (kVK_ANSI_RightBracket, 1),
    ]
    private static let homeRow: [(Int, CGFloat)] = [
        (kVK_ANSI_A, 1), (kVK_ANSI_S, 1), (kVK_ANSI_D, 1), (kVK_ANSI_F, 1), (kVK_ANSI_G, 1), (kVK_ANSI_H, 1),
        (kVK_ANSI_J, 1), (kVK_ANSI_K, 1), (kVK_ANSI_L, 1), (kVK_ANSI_Semicolon, 1), (kVK_ANSI_Quote, 1),
    ]
    private static let bottomLetters: [(Int, CGFloat)] = [
        (kVK_ANSI_Z, 1), (kVK_ANSI_X, 1), (kVK_ANSI_C, 1), (kVK_ANSI_V, 1), (kVK_ANSI_B, 1), (kVK_ANSI_N, 1),
        (kVK_ANSI_M, 1), (kVK_ANSI_Comma, 1), (kVK_ANSI_Period, 1), (kVK_ANSI_Slash, 1),
    ]
    private static let digits: [(Int, CGFloat)] = [
        (kVK_ANSI_1, 1), (kVK_ANSI_2, 1), (kVK_ANSI_3, 1), (kVK_ANSI_4, 1), (kVK_ANSI_5, 1),
        (kVK_ANSI_6, 1), (kVK_ANSI_7, 1), (kVK_ANSI_8, 1), (kVK_ANSI_9, 1), (kVK_ANSI_0, 1),
    ]
    private static let modifierRow: [(Int, CGFloat)] = [
        (kVK_Function, 1), (kVK_Control, 1), (kVK_Option, 1), (kVK_Command, 1.25),
        (kVK_Space, 5), (kVK_RightCommand, 1.25), (kVK_RightOption, 1),
    ]

    static let macBookANSI: [LayerKeyCap] = rows([
        (0, [(kVK_ANSI_Grave, 1)] + digits + [(kVK_ANSI_Minus, 1), (kVK_ANSI_Equal, 1), (kVK_Delete, 1.5)]),
        (1, [(kVK_Tab, 1.5)] + letterRow1 + [(kVK_ANSI_Backslash, 1)]),
        (2, [(kVK_CapsLock, 1.75)] + homeRow + [(kVK_Return, 1.75)]),
        (3, [(kVK_Shift, 2.25)] + bottomLetters + [(kVK_RightShift, 2.25)]),
        (4, modifierRow),
    ]) + arrows

    /// ISO: § top left, the key left of Z, and a tall Return with the
    /// backslash key beside its lower half.
    static let macBookISO: [LayerKeyCap] = rows([
        (0, [(kVK_ISO_Section, 1)] + digits + [(kVK_ANSI_Minus, 1), (kVK_ANSI_Equal, 1), (kVK_Delete, 1.5)]),
        (1, [(kVK_Tab, 1.75)] + letterRow1),
        (2, [(kVK_CapsLock, 1.75)] + homeRow + [(kVK_ANSI_Backslash, 1)]),
        (3, [(kVK_Shift, 1.25), (kVK_ANSI_Grave, 1)] + bottomLetters + [(kVK_RightShift, 2.25)]),
        (4, modifierRow),
    ]) + arrows + [tallReturn]

    /// JIS: ¥ on the number row, _ left of right Shift, Eisū and Kana beside
    /// the shorter space bar, and a tall Return.
    static let macBookJIS: [LayerKeyCap] = rows([
        (0, digits + [(kVK_ANSI_Minus, 1), (kVK_ANSI_Equal, 1), (kVK_JIS_Yen, 1), (kVK_Delete, 1.5)]),
        (1, [(kVK_Tab, 1.75)] + letterRow1),
        (2, [(kVK_CapsLock, 1.75)] + homeRow + [(kVK_ANSI_Backslash, 1)]),
        (3, [(kVK_Shift, 2.25)] + bottomLetters + [(kVK_JIS_Underscore, 1), (kVK_RightShift, 1.25)]),
        (4, [(kVK_Function, 1), (kVK_Control, 1), (kVK_Option, 1), (kVK_Command, 1.25), (kVK_JIS_Eisu, 1),
             (kVK_Space, 3), (kVK_JIS_Kana, 1), (kVK_RightCommand, 1.25), (-1, 0.5)]),
    ]) + arrows + [tallReturn]

    private static let tallReturn = LayerKeyCap(keyCode: UInt16(kVK_Return),
                                                frame: CGRect(x: 13.75, y: 1, width: 0.75, height: 2))

    /// Every key on the current layout, for layer actions like Blank unset keys.
    static var allKeyCodes: [UInt16] { macBook(.current()).map(\.keyCode) }
}
