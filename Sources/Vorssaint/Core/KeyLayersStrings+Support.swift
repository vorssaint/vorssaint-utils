// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

extension KeyLayersStrings {
    /// Every label the Keyboard Layers page can show, for Settings search.
    var searchKeywords: [String] {
        [enableToggle, addLayer, deleteLayer, layerName, layerKey, noLayerKey, mode, modeHold, modeHoldLock,
         modeToggle, scope, scopeBuiltIn, scopeAll, scopeExternal, tapAction, tapNothing, legendNormal,
         legendBlank, legendAssigned, blankUnset, restoreNormal, clearLayer, importButton, importTitle, presets,
         presetIJKL, presetHJKL, topRowNote, tryIt, unsetModifiersLabel, takeOverButton, combineButton,
         whenInFront, whenOpen]
    }

    /// A layer's name as shown. A layer whose name was cleared shows its
    /// number, so two layers never read the same.
    func name(of layer: KeyLayer, in layers: [KeyLayer]) -> String {
        guard layer.name.isEmpty else { return layer.name }
        let number = (layers.firstIndex { $0.id == layer.id } ?? layers.count) + 1
        return String(format: newLayerNameFormat, number)
    }

    /// A modifier's name, for hover text and VoiceOver on modifier key caps.
    func modifierName(_ modifier: GlobalShortcutModifiers) -> String {
        switch modifier {
        case .shift: return keyShift
        case .control: return keyControl
        case .option: return keyOption
        default: return keyCommand
        }
    }

    /// A key's spoken and written name in this language, for pickers,
    /// tooltips, warnings and VoiceOver. Printable keys use what they type;
    /// `capsLock` comes from the Super key's strings, which already name it.
    func keyName(_ keyCode: UInt16, capsLock: String,
                 typed: (UInt16) -> String? = { _ in nil }) -> String {
        switch Int(keyCode) {
        case kVK_CapsLock: return capsLock
        case kVK_Command: return String(format: leftKeyFormat, keyCommand)
        case kVK_RightCommand: return String(format: rightKeyFormat, keyCommand)
        case kVK_Option: return String(format: leftKeyFormat, keyOption)
        case kVK_RightOption: return String(format: rightKeyFormat, keyOption)
        case kVK_Control: return String(format: leftKeyFormat, keyControl)
        case kVK_RightControl: return String(format: rightKeyFormat, keyControl)
        case kVK_Shift: return String(format: leftKeyFormat, keyShift)
        case kVK_RightShift: return String(format: rightKeyFormat, keyShift)
        case kVK_Escape: return keyEscape
        case kVK_Return, kVK_ANSI_KeypadEnter: return keyReturn
        case kVK_Delete: return keyDelete
        case kVK_ForwardDelete: return keyForwardDelete
        case kVK_Tab: return keyTab
        case kVK_Space: return keySpace
        case kVK_Home: return keyHome
        case kVK_End: return keyEnd
        case kVK_PageUp: return keyPageUp
        case kVK_PageDown: return keyPageDown
        case kVK_Help: return keyInsert
        case kVK_LeftArrow: return keyLeftArrow
        case kVK_RightArrow: return keyRightArrow
        case kVK_UpArrow: return keyUpArrow
        case kVK_DownArrow: return keyDownArrow
        case kVK_ANSI_KeypadClear: return keyKeypadClear
        default:
            let legend = KeyLayerKeys.names[keyCode]?.legend
            return typed(keyCode) ?? legend ?? "?"
        }
    }
}
