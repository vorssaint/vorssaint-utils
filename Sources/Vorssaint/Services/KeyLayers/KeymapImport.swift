// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Reads keymaps exported by keyboard configurators and turns one of their
/// layers into a `KeyLayer`.
///
/// No per-keyboard definition files are needed. The export's own base layer
/// says what every position is: if a position types J on the base layer, then
/// whatever the imported layer holds at that position is what J does there.
///
/// Formats: Keychron Launcher (numeric QMK keycodes, both numbering eras),
/// VIA's `.layout.json` and Vial's `.vil` (QMK keycode names). Keycode values
/// and names follow QMK's `quantum/keycodes.h` and `data/constants/keycodes`
/// (GPL-2.0-or-later), and the pre-0.19 numbering VIA keeps in
/// `src/utils/key-to-byte/v10.ts`.
enum KeymapImport {
    enum ImportError: Error, Equatable {
        case notAKeymap
        case noLayers
    }

    /// One decoded QMK keycode, reduced to what an import can use.
    enum Keycode: Equatable {
        case none
        case transparent
        /// A plain key (HID usage), possibly wrapped in modifiers.
        case key(usage: UInt8, modifiers: GlobalShortcutModifiers)
        /// A key that turns a layer on: MO, TG, TT, OSL, or the hold of LT.
        case layerKey(layer: Int)
        /// F1–F24 and the media and system codes: deliberately not imported.
        case functionKey
        case unsupported
    }

    enum SkipReason: Equatable { case functionKey, unsupportedKeycode, unknownPosition }

    struct Skip: Equatable {
        let position: Int
        let reason: SkipReason
    }

    struct ImportedLayer: Equatable {
        var mappings: [LayerMapping]
        var skipped: [Skip]
        /// How many positions on the base layer hold this layer.
        var layerKeyCount: Int
    }

    struct Keymap: Equatable {
        /// Every layer, each position in the same order on every layer.
        let layers: [[Keycode]]

        /// The layer a layer's keys are read against: the lowest layer holding a
        /// key that turns it on, or layer 0.
        func baseLayer(for layer: Int) -> Int {
            for index in 0..<min(layer, layers.count) where layers[index].contains(.layerKey(layer: layer)) {
                return index
            }
            return 0
        }

        func layer(_ index: Int, keepBlankKeys: Bool) -> ImportedLayer {
            let base = baseLayer(for: index)
            var result = ImportedLayer(mappings: [], skipped: [], layerKeyCount: 0)
            guard layers.indices.contains(index) else { return result }
            result.layerKeyCount = layers[base].filter { $0 == .layerKey(layer: index) }.count
            for (position, code) in layers[index].enumerated() where code != .transparent {
                guard let physical = physicalKey(at: position, from: base) else {
                    // Empty positions, layer keys and keys this feature does
                    // not support on the base: only worth reporting when the
                    // layer meant something there.
                    let baseCode = baseKeycode(at: position, from: base)
                    if code != .none, baseCode != .none, !isLayerKey(baseCode) {
                        result.skipped.append(Skip(position: position, reason: skipReason(code, base: true)))
                    }
                    continue
                }
                switch code {
                case .transparent:
                    continue  // Filtered by the loop; kept for an exhaustive switch.
                case .none:
                    if keepBlankKeys, !KeyLayerKeys.isModifier(physical) {
                        result.mappings.append(LayerMapping(physicalKeyCode: physical,
                                                            output: .blocked))
                    }
                case .key(let usage, let modifiers):
                    guard let output = KeyLayerKeys.keyCodeForHIDUsage[usage],
                          KeyLayerKeys.canBeOutput(output),
                          KeyLayerKeys.canBeMapped(physical) else {
                        result.skipped.append(Skip(position: position,
                                                   reason: KeyLayerKeys.isFunctionKeyUsage(usage)
                                                       ? .functionKey : .unsupportedKeycode))
                        continue
                    }
                    if output == physical, modifiers.isEmpty { continue }
                    result.mappings.append(LayerMapping(
                        physicalKeyCode: physical, output: .key(keyCode: output, modifiers: modifiers, exact: false)))
                case .layerKey, .functionKey, .unsupported:
                    result.skipped.append(Skip(position: position, reason: skipReason(code, base: false)))
                }
            }
            // A key can sit at two positions (a split board's two spaces). The
            // first meaningful assignment wins over a blank.
            var seen: [UInt16: Int] = [:]
            var unique: [LayerMapping] = []
            for mapping in result.mappings {
                if let index = seen[mapping.physicalKeyCode] {
                    if unique[index].output == .blocked, mapping.output != .blocked { unique[index] = mapping }
                } else {
                    seen[mapping.physicalKeyCode] = unique.count
                    unique.append(mapping)
                }
            }
            result.mappings = unique
            return result
        }

        private func isLayerKey(_ code: Keycode) -> Bool {
            if case .layerKey = code { return true }
            return false
        }

        private func skipReason(_ code: Keycode, base: Bool) -> SkipReason {
            switch code {
            case .functionKey: return .functionKey
            case .key(let usage, _) where KeyLayerKeys.isFunctionKeyUsage(usage): return .functionKey
            default: return base ? .unknownPosition : .unsupportedKeycode
            }
        }

        /// What the base holds at a position, looking further down through
        /// transparent keys when the base is itself a layer.
        private func baseKeycode(at position: Int, from base: Int) -> Keycode {
            var layer = base
            while layer >= 0 {
                guard layers[layer].indices.contains(position) else { return .none }
                let code = layers[layer][position]
                if code != .transparent { return code }
                layer -= 1
            }
            return .none
        }

        private func physicalKey(at position: Int, from base: Int) -> UInt16? {
            guard case .key(let usage, let modifiers) = baseKeycode(at: position, from: base),
                  modifiers.isEmpty else { return nil }
            return KeyLayerKeys.keyCodeForHIDUsage[usage]
        }
    }

    // MARK: - Parsing

    static func parse(_ data: Data) throws -> Keymap {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any] else { throw ImportError.notAKeymap }
        let keymap: Keymap
        if let layers = root["keymap"] as? [[[String: Any]]] {
            keymap = parseKeychron(layers)
        } else if let layers = root["layout"] as? [[[Any]]] {
            let protocolVersion = root["vial_protocol"] as? Int ?? 6
            keymap = Keymap(layers: layers.map { rows in
                rows.flatMap { $0 }.map { decode(name: $0, newNumbering: protocolVersion >= 6) }
            })
        } else if let layers = root["layers"] as? [[Any]] {
            keymap = Keymap(layers: layers.map { layer in
                layer.map { decode(name: $0, newNumbering: true) }
            })
        } else {
            throw ImportError.notAKeymap
        }
        guard keymap.layers.count > 1 else { throw ImportError.noLayers }
        return keymap
    }

    /// Keychron Launcher writes `{"keymap": [[{row, col, val}]]}`. Positions are
    /// ordered by row then column so every layer lines up.
    private static func parseKeychron(_ layers: [[[String: Any]]]) -> Keymap {
        let ordered: [[Int]] = layers.map { entries in
            entries.compactMap { entry -> (Int, Int, Int)? in
                guard let row = entry["row"] as? Int, let col = entry["col"] as? Int,
                      let value = entry["val"] as? Int else { return nil }
                return (row, col, value)
            }
            .sorted { ($0.0, $0.1) < ($1.0, $1.1) }
            .map(\.2)
        }
        let newNumbering = usesNewNumbering(ordered.flatMap { $0 })
        return Keymap(layers: ordered.map { $0.map { decode(value: $0, newNumbering: newNumbering) } })
    }

    /// QMK renumbered its layer keycodes in 0.19 (2022-11). Only blocks that
    /// mean a layer key in one scheme and nothing in the other decide it:
    /// 0x5200–0x521F is DF in the old scheme and TO in the new one, so it is
    /// left out.
    static func usesNewNumbering(_ values: [Int]) -> Bool {
        let new = values.contains { (0x5220...0x52DF).contains($0) }
        let old = values.contains { (0x5100...0x511F).contains($0) || (0x5300...0x541F).contains($0)
            || (0x5800...0x581F).contains($0) }
        return new || !old
    }

    // MARK: - Numeric keycodes

    static func decode(value: Int, newNumbering: Bool) -> Keycode {
        switch value {
        case 0x0000: return .none
        case 0x0001: return .transparent
        case 0x0004...0x00A4, 0x00E0...0x00E7:
            return basic(UInt8(value), modifiers: [])
        case 0x00A5...0x00DF:
            // Not HID usages in QMK: system, media, Mission Control, mouse keys.
            return .functionKey
        case 0x0100...0x1FFF:
            return basic(UInt8(value & 0xFF), modifiers: modifiers(qmkMask: (value >> 8) & 0x1F))
        case 0x4000...0x4FFF:
            return .layerKey(layer: (value >> 8) & 0x0F)
        default:
            break
        }
        let ranges: [ClosedRange<Int>] = newNumbering
            ? [0x5220...0x523F, 0x5260...0x527F, 0x5280...0x529F, 0x52C0...0x52DF]   // MO TG OSL TT
            : [0x5100...0x511F, 0x5300...0x531F, 0x5400...0x541F, 0x5800...0x581F]
        if let range = ranges.first(where: { $0.contains(value) }) {
            return .layerKey(layer: value - range.lowerBound)
        }
        return .unsupported
    }

    private static func basic(_ usage: UInt8, modifiers: GlobalShortcutModifiers) -> Keycode {
        if KeyLayerKeys.isFunctionKeyUsage(usage) { return .functionKey }
        guard KeyLayerKeys.keyCodeForHIDUsage[usage] != nil else { return .unsupported }
        return .key(usage: usage, modifiers: modifiers)
    }

    /// QMK's five-bit mod mask: Ctrl, Shift, Alt, GUI, and a right-hand bit
    /// that does not matter for what reaches an app.
    private static func modifiers(qmkMask: Int) -> GlobalShortcutModifiers {
        var modifiers: GlobalShortcutModifiers = []
        if qmkMask & 0x01 != 0 { modifiers.insert(.control) }
        if qmkMask & 0x02 != 0 { modifiers.insert(.shift) }
        if qmkMask & 0x04 != 0 { modifiers.insert(.option) }
        if qmkMask & 0x08 != 0 { modifiers.insert(.command) }
        return modifiers
    }

    // MARK: - Keycode names (VIA and Vial)

    static func decode(name raw: Any, newNumbering: Bool) -> Keycode {
        if let number = raw as? Int {
            return number < 0 ? .none : decode(value: number, newNumbering: newNumbering)
        }
        guard let text = raw as? String else { return .none }
        let name = text.replacingOccurrences(of: " ", with: "")
        if name.isEmpty { return .none }
        if name.hasPrefix("0x"), let value = Int(name.dropFirst(2), radix: 16) {
            return decode(value: value, newNumbering: newNumbering)
        }
        if let open = name.firstIndex(of: "("), name.hasSuffix(")") {
            let function = String(name[..<open])
            let argument = String(name[name.index(after: open)..<name.index(before: name.endIndex)])
            return decode(function: function, argument: argument, newNumbering: newNumbering)
        }
        switch name {
        case "KC_NO", "XXXXXXX": return .none
        case "KC_TRNS", "KC_TRANSPARENT", "_______": return .transparent
        default: break
        }
        if let usage = usageForName[name] { return basic(usage, modifiers: []) }
        if functionKeyNames.contains(name) { return .functionKey }
        return .unsupported
    }

    private static func decode(function: String, argument: String, newNumbering: Bool) -> Keycode {
        switch function {
        case "MO", "TG", "TT", "OSL":
            return Int(argument).map { .layerKey(layer: $0) } ?? .unsupported
        case "LT":
            let parts = argument.split(separator: ",")
            return parts.first.flatMap { Int($0) }.map { .layerKey(layer: $0) } ?? .unsupported
        default:
            break
        }
        // Vial spells layer-tap LT1(KC_A).
        if function.hasPrefix("LT"), let layer = Int(function.dropFirst(2)) {
            return .layerKey(layer: layer)
        }
        guard let wrapper = modifierWrappers[function] else { return .unsupported }
        switch decode(name: argument, newNumbering: newNumbering) {
        case .key(let usage, let inner):
            return .key(usage: usage, modifiers: inner.union(wrapper))
        case let other:
            return other == .functionKey ? .functionKey : .unsupported
        }
    }

    private static let modifierWrappers: [String: GlobalShortcutModifiers] = [
        "LCTL": .control, "RCTL": .control, "C": .control,
        "LSFT": .shift, "RSFT": .shift, "S": .shift,
        "LALT": .option, "RALT": .option, "LOPT": .option, "ROPT": .option, "ALGR": .option, "A": .option,
        "LGUI": .command, "RGUI": .command, "LCMD": .command, "RCMD": .command, "LWIN": .command,
        "RWIN": .command, "G": .command,
        "HYPR": [.control, .shift, .option, .command], "MEH": [.control, .shift, .option],
        "LCA": [.control, .option], "LSA": [.shift, .option], "LCS": [.control, .shift],
        "LCG": [.control, .command], "LSG": [.shift, .command], "LAG": [.option, .command],
        "SGUI": [.shift, .command], "SCMD": [.shift, .command],
    ]

    private static let functionKeyNames: Set<String> = Set((1...24).map { "KC_F\($0)" })

    /// QMK names, current and legacy, for every HID usage the feature knows.
    static let usageForName: [String: UInt8] = {
        var table: [String: UInt8] = [:]
        for (index, letter) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() {
            table["KC_\(letter)"] = UInt8(0x04 + index)
        }
        for (index, digit) in "1234567890".enumerated() {
            table["KC_\(digit)"] = UInt8(0x1E + index)
        }
        let named: [(UInt8, [String])] = [
            (0x28, ["KC_ENTER", "KC_ENT"]), (0x29, ["KC_ESCAPE", "KC_ESC"]),
            (0x2A, ["KC_BACKSPACE", "KC_BSPC", "KC_BSPACE"]), (0x2B, ["KC_TAB"]),
            (0x2C, ["KC_SPACE", "KC_SPC"]), (0x2D, ["KC_MINUS", "KC_MINS"]),
            (0x2E, ["KC_EQUAL", "KC_EQL"]), (0x2F, ["KC_LEFT_BRACKET", "KC_LBRACKET", "KC_LBRC"]),
            (0x30, ["KC_RIGHT_BRACKET", "KC_RBRACKET", "KC_RBRC"]),
            (0x31, ["KC_BACKSLASH", "KC_BSLASH", "KC_BSLS"]), (0x32, ["KC_NONUS_HASH", "KC_NUHS"]),
            (0x33, ["KC_SEMICOLON", "KC_SCOLON", "KC_SCLN"]), (0x34, ["KC_QUOTE", "KC_QUOT"]),
            (0x35, ["KC_GRAVE", "KC_GRV", "KC_ZKHK"]), (0x36, ["KC_COMMA", "KC_COMM"]),
            (0x37, ["KC_DOT"]), (0x38, ["KC_SLASH", "KC_SLSH"]),
            (0x39, ["KC_CAPS_LOCK", "KC_CAPSLOCK", "KC_CAPS", "KC_CLCK"]),
            (0x49, ["KC_INSERT", "KC_INS"]), (0x4A, ["KC_HOME"]), (0x4B, ["KC_PAGE_UP", "KC_PGUP"]),
            (0x4C, ["KC_DELETE", "KC_DEL"]), (0x4D, ["KC_END"]),
            (0x4E, ["KC_PAGE_DOWN", "KC_PGDOWN", "KC_PGDN"]), (0x4F, ["KC_RIGHT", "KC_RGHT"]),
            (0x50, ["KC_LEFT"]), (0x51, ["KC_DOWN"]), (0x52, ["KC_UP"]),
            (0x53, ["KC_NUM_LOCK", "KC_NUMLOCK", "KC_NUM", "KC_NLCK"]),
            (0x54, ["KC_KP_SLASH", "KC_PSLS"]), (0x55, ["KC_KP_ASTERISK", "KC_PAST"]),
            (0x56, ["KC_KP_MINUS", "KC_PMNS"]), (0x57, ["KC_KP_PLUS", "KC_PPLS"]),
            (0x58, ["KC_KP_ENTER", "KC_PENT"]), (0x63, ["KC_KP_DOT", "KC_PDOT"]),
            (0x64, ["KC_NONUS_BACKSLASH", "KC_NUBS"]), (0x67, ["KC_KP_EQUAL", "KC_PEQL"]),
            (0x85, ["KC_KP_COMMA", "KC_PCMM"]), (0x87, ["KC_INTERNATIONAL_1", "KC_INT1", "KC_RO"]),
            (0x89, ["KC_INTERNATIONAL_3", "KC_INT3", "KC_JYEN"]),
            (0x90, ["KC_LANGUAGE_1", "KC_LANG1", "KC_LNG1", "KC_HAEN"]),
            (0x91, ["KC_LANGUAGE_2", "KC_LANG2", "KC_LNG2", "KC_HANJ"]),
            (0xE0, ["KC_LEFT_CTRL", "KC_LCTRL", "KC_LCTL"]),
            (0xE1, ["KC_LEFT_SHIFT", "KC_LSHIFT", "KC_LSFT"]),
            (0xE2, ["KC_LEFT_ALT", "KC_LALT", "KC_LOPT"]),
            (0xE3, ["KC_LEFT_GUI", "KC_LGUI", "KC_LCMD", "KC_LWIN"]),
            (0xE4, ["KC_RIGHT_CTRL", "KC_RCTRL", "KC_RCTL"]),
            (0xE5, ["KC_RIGHT_SHIFT", "KC_RSHIFT", "KC_RSFT"]),
            (0xE6, ["KC_RIGHT_ALT", "KC_RALT", "KC_ROPT", "KC_ALGR"]),
            (0xE7, ["KC_RIGHT_GUI", "KC_RGUI", "KC_RCMD", "KC_RWIN"]),
        ]
        for (usage, names) in named { for name in names { table[name] = usage } }
        for digit in 1...9 {
            table["KC_KP_\(digit)"] = UInt8(0x58 + digit)
            table["KC_P\(digit)"] = UInt8(0x58 + digit)
        }
        table["KC_KP_0"] = 0x62
        table["KC_P0"] = 0x62
        return table
    }()
}
