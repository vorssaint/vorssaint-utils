// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

private func key(_ code: Int) -> UInt16 { UInt16(code) }
private let ansiKeys = KeyboardLayoutGeometry.macBook(.ansi).map(\.keyCode)

// MARK: - Model

enum KeyLayerModelTests {
    static func run(_ suite: TestSuite) {
        suite.run("key layers: storage") { storage(suite) }
        suite.run("key layers: sanitize") { sanitize(suite) }
        suite.run("key layers: layer actions") { layerActions(suite) }
    }

    static func sampleLayer() -> KeyLayer {
        KeyLayer(name: "Nav", colorIndex: 2,
                 trigger: LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .builtIn),
                 mode: .holdDoubleTapToLock,
                 tapAction: .key(keyCode: key(kVK_Escape), modifiers: [], exact: false),
                 unsetKeyModifiers: [.control, .option],
                 mappings: [
                     LayerMapping(physicalKeyCode: key(kVK_ANSI_J), output: .key(keyCode: key(kVK_LeftArrow), modifiers: [], exact: false)),
                     LayerMapping(physicalKeyCode: key(kVK_ANSI_O),
                                  output: .key(keyCode: key(kVK_Home), modifiers: [.command], exact: true)),
                     LayerMapping(physicalKeyCode: key(kVK_ANSI_Q), output: .blocked),
                 ])
    }

    private static func storage(_ suite: TestSuite) {
        let configuration = KeyLayerConfiguration(layers: [sampleLayer()], tapTermMilliseconds: 250)
        let decoded = KeyLayerStorage.decode(KeyLayerStorage.encode(configuration))
        suite.expect(decoded == configuration, "round trip through json preserves every field")

        let unknownOutput = """
        {"version":1,"layers":[{"id":"\(UUID().uuidString)","name":"N","colorIndex":0,
        "mode":"hold","unsetKeyModifiers":[],"mappings":[
          {"key":38,"output":{"kind":"macro"}},
          {"key":40,"output":{"kind":"key","keyCode":125,"modifiers":[]}}]}]}
        """
        let partial = KeyLayerStorage.decode(unknownOutput)
        suite.expect(partial?.layers.first?.mappings.count == 1,
                     "unknown output decodes to a dropped mapping, not a failed load")
        suite.expect(KeyLayerStorage.decode("{nope") == nil, "corrupt json decodes to nil")
        suite.expect(KeyLayerStorage.decode("") == nil, "empty stored value decodes to nil")
        let defaults = UserDefaults(suiteName: "com.vorssaint.tests.keyLayers")!
        defaults.removeObject(forKey: DefaultsKey.keyLayersConfiguration)
        suite.expect(KeyLayerStorage.load(from: defaults, defaultName: "Navigation", keyboardKeys: ansiKeys) == KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys),
                     "nothing stored loads the default configuration")
        let first = KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys)
        suite.expect(first.layers.count == 1 && first.layers[0].trigger?.keyCode == KeyLayerKeys.capsLock
                         && first.layers[0].trigger?.scope == .builtIn && first.layers[0].mode == .hold
                         && first.layers[0].tapAction == nil
                         && KeyLayerPreset.navigationIJKL.layerMappings.allSatisfy { first.layers[0].mappings.contains($0) },
                     "default is one hold layer on the built-in caps lock with the IJKL navigation keys")
        let presetKeys = Set(KeyLayerPreset.navigationIJKL.layerMappings.map(\.physicalKeyCode))
        let unassigned = ansiKeys.filter {
            KeyLayerKeys.canBeMapped($0) && $0 != KeyLayerKeys.capsLock && !presetKeys.contains($0)
        }
        suite.expect(!unassigned.isEmpty && unassigned.allSatisfy { first.layers[0].mapping(for: $0)?.output == .blocked }
                         && first.layers[0].mapping(for: KeyLayerKeys.capsLock) == nil,
                     "default blanks every other key on the keyboard, but not its own layer key")
        suite.expect(KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys) == KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys),
                     "the default configuration is stable across launches")
    }

    private static func sanitize(_ suite: TestSuite) {
        var configuration = KeyLayerConfiguration(layers: [sampleLayer()], tapTermMilliseconds: 5)
        suite.expect(KeyLayerConfiguration.sanitized(configuration).tapTermMilliseconds == 120,
                     "sanitize clamps tap term up to 120")
        configuration.tapTermMilliseconds = 9_000
        suite.expect(KeyLayerConfiguration.sanitized(configuration).tapTermMilliseconds == 400,
                     "sanitize clamps tap term down to 400")

        var second = sampleLayer()
        second.trigger = LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .all)
        var external = sampleLayer()
        external.trigger = LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .external)
        let duplicated = KeyLayerConfiguration.sanitized(
            KeyLayerConfiguration(layers: [sampleLayer(), second, external]))
        suite.expect(duplicated.layers[1].trigger == nil,
                     "sanitize drops a second layer key that overlaps on the same keyboards")
        suite.expect(duplicated.layers[2].trigger != nil,
                     "built-in and external scopes of one key do not overlap")

        var badTrigger = sampleLayer()
        badTrigger.trigger = LayerTrigger(keyCode: key(kVK_F5), scope: .builtIn)
        suite.expect(KeyLayerConfiguration.sanitized(KeyLayerConfiguration(layers: [badTrigger]))
                         .layers[0].trigger == nil,
                     "a function key can never be a layer key")
        suite.expect(!KeyLayerKeys.canBeLayerKey(key(kVK_Space)) && !KeyLayerKeys.canBeLayerKey(key(kVK_ANSI_A)),
                     "typing keys are not layer keys yet")
        suite.expect(KeyLayerKeys.canBeLayerKey(key(kVK_RightCommand)) && KeyLayerKeys.canBeLayerKey(key(kVK_Escape)),
                     "right command and escape can be layer keys")

        var outputs = sampleLayer()
        outputs.mappings = [
            LayerMapping(physicalKeyCode: key(kVK_ANSI_K), output: .key(keyCode: KeyLayerKeys.capsLock, modifiers: [], exact: false)),
            LayerMapping(physicalKeyCode: key(kVK_ANSI_L), output: .key(keyCode: key(kVK_F1), modifiers: [], exact: false)),
            LayerMapping(physicalKeyCode: key(kVK_Shift), output: .blocked),
            LayerMapping(physicalKeyCode: key(kVK_ANSI_M), output: .key(keyCode: key(kVK_DownArrow), modifiers: [], exact: false)),
        ]
        let cleaned = KeyLayerConfiguration.sanitized(KeyLayerConfiguration(layers: [outputs])).layers[0]
        suite.expect(cleaned.mappings.map(\.physicalKeyCode) == [key(kVK_ANSI_M)],
                     "sanitize drops layer-key outputs, function-key outputs and mapped modifiers")
    }

    private static func layerActions(_ suite: TestSuite) {
        let all = [key(kVK_ANSI_J), key(kVK_ANSI_Q), key(kVK_ANSI_A), key(kVK_Shift),
                   KeyLayerKeys.capsLock]
        let blanked = sampleLayer().blankingUnsetKeys(allKeyCodes: all)
        suite.expect(blanked.mapping(for: key(kVK_ANSI_A))?.output == .blocked,
                     "blank unset keys blanks a normal key")
        suite.expect(blanked.mapping(for: key(kVK_Shift)) == nil
                         && blanked.mapping(for: KeyLayerKeys.capsLock) == nil,
                     "blank unset keys never blanks modifiers or the layer key")
        suite.expect(blanked.mapping(for: key(kVK_ANSI_J))?.output
                         == .key(keyCode: key(kVK_LeftArrow), modifiers: [], exact: false),
                     "blank unset keys leaves assigned keys alone")
        let restored = blanked.restoringNormalKeys()
        suite.expect(!restored.mappings.contains { $0.output == .blocked },
                     "restore normal keys removes every blank")
        suite.expect(restored.mappings.count == 2, "restore normal keys keeps assigned keys")
        let cleared = sampleLayer().cleared()
        suite.expect(cleared.mappings.isEmpty && cleared.name == "Nav" && cleared.trigger != nil
                         && cleared.mode == .holdDoubleTapToLock,
                     "a cleared layer keeps its name, key and mode")
        var edited = sampleLayer()
        edited.setOutput(nil, for: key(kVK_ANSI_J))
        suite.expect(edited.mapping(for: key(kVK_ANSI_J)) == nil && edited.mappings.count == 2,
                     "making a key normal removes only that key's mapping")
    }
}

// MARK: - Engine

enum KeyLayerEngineTests {
    static let nav = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
    static let num = UUID(uuidString: "00000000-0000-4000-8000-0000000000A2")!
    static let j = key(kVK_ANSI_J), l = key(kVK_ANSI_L), u = key(kVK_ANSI_U), q = key(kVK_ANSI_Q)
    static let left = key(kVK_LeftArrow), right = key(kVK_RightArrow)
    static let ms: UInt64 = 1_000_000

    static func navLayer(mode: LayerMode = .hold, tap: LayerOutput? = nil,
                         unset: GlobalShortcutModifiers = []) -> KeyLayer {
        KeyLayer(id: nav, name: "Nav", trigger: LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .builtIn),
                 mode: mode, tapAction: tap, unsetKeyModifiers: unset, mappings: [
                     LayerMapping(physicalKeyCode: j, output: .key(keyCode: left, modifiers: [], exact: false)),
                     LayerMapping(physicalKeyCode: l, output: .key(keyCode: right, modifiers: [], exact: false)),
                     LayerMapping(physicalKeyCode: u, output: .key(keyCode: left, modifiers: [.command, .option], exact: false)),
                     LayerMapping(physicalKeyCode: key(kVK_ANSI_O), output: .key(keyCode: key(kVK_End), modifiers: [.command], exact: true)),
                     LayerMapping(physicalKeyCode: q, output: .blocked),
                 ])
    }

    static func engine(_ layers: [KeyLayer]) -> KeyLayerEngine {
        KeyLayerEngine(configuration: KeyLayerConfiguration(layers: layers))
    }

    static func run(_ suite: TestSuite) {
        suite.run("key layers: engine mapping") { mapping(suite) }
        suite.run("key layers: engine release order") { releaseOrder(suite) }
        suite.run("key layers: engine taps and locks") { taps(suite) }
        suite.run("key layers: engine stacking and reset") { stacking(suite) }
    }

    private static func down(_ e: inout KeyLayerEngine, _ code: UInt16,
                             _ flags: GlobalShortcutModifiers = [], repeat isRepeat: Bool = false) -> KeyLayerEngine.Decision {
        e.handle(.keyDown(keyCode: code, flags: flags, isRepeat: isRepeat))[0]
    }

    private static func mapping(_ suite: TestSuite) {
        var e = engine([navLayer()])
        suite.expect(down(&e, j) == .pass, "with the layer key up nothing is touched")
        _ = e.handle(.keyUp(keyCode: j))
        let activated = e.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        suite.expect(activated == [.swallow, .activeLayersChanged([nav])],
                     "the layer key is swallowed and turns the layer on")
        suite.expect(down(&e, j) == .replace(keyCode: left, flags: []), "hold maps j to left arrow")
        suite.expect(e.handle(.keyUp(keyCode: j)) == [.replace(keyCode: left, flags: [])],
                     "the release follows the press")
        suite.expect(down(&e, l, [.shift]) == .replace(keyCode: right, flags: [.shift]),
                     "physical modifiers merge into the output")
        _ = e.handle(.keyUp(keyCode: l))
        suite.expect(down(&e, u, [.shift]) == .replace(keyCode: left, flags: [.shift, .command, .option]),
                     "output modifiers merge with held ones")
        _ = e.handle(.keyUp(keyCode: u))
        suite.expect(down(&e, key(kVK_ANSI_O), [.shift]) == .replace(keyCode: key(kVK_End), flags: [.command]),
                     "exact output drops held modifiers")
        _ = e.handle(.keyUp(keyCode: key(kVK_ANSI_O)))
        suite.expect(down(&e, key(kVK_ANSI_T)) == .pass, "normal key passes through")
        _ = e.handle(.keyUp(keyCode: key(kVK_ANSI_T)))
        suite.expect(down(&e, q) == .swallow, "blank key is swallowed on the way down")
        suite.expect(e.handle(.keyUp(keyCode: q)) == [.swallow], "and on the way up")

        var hyper = engine([navLayer(unset: [.control, .option])])
        _ = hyper.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        suite.expect(down(&hyper, key(kVK_ANSI_T)) == .replace(keyCode: key(kVK_ANSI_T), flags: [.control, .option]),
                     "unset key gains unsetKeyModifiers when set")
        suite.expect(down(&hyper, j) == .replace(keyCode: left, flags: []),
                     "mapped keys ignore unsetKeyModifiers")
        suite.expect(down(&hyper, q) == .replace(keyCode: q, flags: [.control, .option]),
                     "a blank key on a layer with unsetKeyModifiers sends them too")
    }

    private static func releaseOrder(_ suite: TestSuite) {
        var e = engine([navLayer()])
        _ = e.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        _ = down(&e, j)
        _ = e.handle(.triggerUp(layerID: nav, timestamp: 900 * ms))
        suite.expect(down(&e, j, repeat: true) == .replace(keyCode: left, flags: []),
                     "autorepeat keeps the press-time output after the layer is released")
        suite.expect(down(&e, j, [.shift], repeat: true) == .replace(keyCode: left, flags: [.shift]),
                     "a modifier pressed during autorepeat joins the repeats")
        suite.expect(e.handle(.keyUp(keyCode: j)) == [.replace(keyCode: left, flags: [.shift])],
                     "release order: trigger up before mapped key up still ends the output")

        var lost = engine([navLayer()])
        _ = lost.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        _ = lost.handle(.triggerDown(layerID: nav, flags: [], timestamp: 5_000 * ms))
        suite.expect(lost.activeLayerIDs == [nav], "a second layer-key down after a lost release keeps the layer")
        _ = lost.handle(.triggerUp(layerID: nav, timestamp: 6_000 * ms))
        suite.expect(lost.activeLayerIDs.isEmpty, "and its release ends the hold, healing the lost one")

        var early = engine([navLayer()])
        _ = down(&early, j)
        _ = early.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        suite.expect(down(&early, j, repeat: true) == .pass,
                     "key pressed before the trigger keeps its base output")
        suite.expect(early.handle(.keyUp(keyCode: j)) == [.pass], "and releases as itself")
        suite.expect(early.handle(.keyUp(keyCode: key(kVK_ANSI_Z))) == [.pass],
                     "a release the engine never saw passes")
    }

    private static func taps(_ suite: TestSuite) {
        let escape = LayerOutput.key(keyCode: key(kVK_Escape), modifiers: [], exact: false)
        var plain = engine([navLayer()])
        _ = plain.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        suite.expect(plain.handle(.triggerUp(layerID: nav, timestamp: 50 * ms))
                         == [.swallow, .activeLayersChanged([])],
                     "quick tap with no tap action does nothing")

        var e = engine([navLayer(tap: escape)])
        _ = e.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        suite.expect(e.handle(.triggerUp(layerID: nav, timestamp: 50 * ms)) == [
            .swallow,
            .postKey(keyCode: key(kVK_Escape), flags: [], down: true),
            .postKey(keyCode: key(kVK_Escape), flags: [], down: false),
            .activeLayersChanged([]),
        ], "quick tap with a tap action posts it")
        _ = e.handle(.triggerDown(layerID: nav, flags: [], timestamp: 1_000 * ms))
        suite.expect(e.handle(.triggerUp(layerID: nav, timestamp: 1_300 * ms)).count == 2,
                     "tap longer than tap term does nothing")
        _ = e.handle(.triggerDown(layerID: nav, flags: [], timestamp: 2_000 * ms))
        _ = down(&e, j)
        _ = e.handle(.keyUp(keyCode: j))
        suite.expect(e.handle(.triggerUp(layerID: nav, timestamp: 2_050 * ms)).count == 2,
                     "tap with another key in between does nothing")
        _ = e.handle(.triggerDown(layerID: nav, flags: [.shift], timestamp: 3_000 * ms))
        suite.expect(e.handle(.triggerUp(layerID: nav, timestamp: 3_050 * ms)).contains(.toggleCapsLock),
                     "shift tap on caps trigger toggles caps lock")

        var lock = engine([navLayer(mode: .holdDoubleTapToLock)])
        _ = lock.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        _ = lock.handle(.triggerUp(layerID: nav, timestamp: 50 * ms))
        _ = lock.handle(.triggerDown(layerID: nav, flags: [], timestamp: 150 * ms))
        _ = lock.handle(.triggerUp(layerID: nav, timestamp: 200 * ms))
        suite.expect(lock.activeLayerIDs == [nav], "double tap locks a holdDoubleTapToLock layer")
        suite.expect(lock.lockedLayerIDs == [nav], "and reports it as locked")
        var lockReport = engine([navLayer(mode: .holdDoubleTapToLock)])
        _ = lockReport.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        _ = lockReport.handle(.triggerUp(layerID: nav, timestamp: 50 * ms))
        _ = lockReport.handle(.triggerDown(layerID: nav, flags: [], timestamp: 150 * ms))
        suite.expect(lockReport.handle(.triggerUp(layerID: nav, timestamp: 200 * ms)).contains(.activeLayersChanged([nav])),
                     "locking by double tap is reported even though the layer never went off")
        suite.expect(down(&lock, j) == .replace(keyCode: left, flags: []), "a locked layer maps keys")
        _ = lock.handle(.keyUp(keyCode: j))
        _ = lock.handle(.triggerDown(layerID: nav, flags: [], timestamp: 5_000 * ms))
        suite.expect(lock.activeLayerIDs.isEmpty, "next press unlocks")
        _ = lock.handle(.triggerUp(layerID: nav, timestamp: 5_050 * ms))
        suite.expect(lock.activeLayerIDs.isEmpty, "and the unlocking press never locks again")

        var hold = engine([navLayer()])
        for start: UInt64 in [0, 150] {
            _ = hold.handle(.triggerDown(layerID: nav, flags: [], timestamp: start * ms))
            _ = hold.handle(.triggerUp(layerID: nav, timestamp: (start + 50) * ms))
        }
        suite.expect(hold.activeLayerIDs.isEmpty, "hold mode never locks on double tap")

        var menu = engine([navLayer()])
        suite.expect(menu.toggleLock(nav) == [.activeLayersChanged([nav])] && menu.lockedLayerIDs == [nav],
                     "the menu can lock a hold layer")
        suite.expect(down(&menu, j) == .replace(keyCode: left, flags: []), "a menu-locked layer maps keys")
        _ = menu.handle(.keyUp(keyCode: j))
        suite.expect(menu.toggleLock(nav) == [.activeLayersChanged([])], "and unlock it")
        suite.expect(menu.toggleLock(UUID()).isEmpty, "an unknown layer is ignored")

        var toggle = engine([navLayer(mode: .toggle)])
        _ = toggle.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        _ = toggle.handle(.triggerUp(layerID: nav, timestamp: 50 * ms))
        suite.expect(toggle.activeLayerIDs == [nav], "toggle mode turns on with a tap")
        _ = toggle.handle(.triggerDown(layerID: nav, flags: [], timestamp: 1_000 * ms))
        suite.expect(toggle.activeLayerIDs.isEmpty, "and off with the next")
    }

    private static func stacking(_ suite: TestSuite) {
        let numLayer = KeyLayer(id: num, name: "Num",
                                trigger: LayerTrigger(keyCode: key(kVK_RightOption), scope: .all),
                                mappings: [LayerMapping(physicalKeyCode: j, output: .key(keyCode: key(kVK_ANSI_Keypad4),
                                                                     modifiers: [], exact: false))])
        var e = engine([navLayer(), numLayer])
        _ = e.handle(.triggerDown(layerID: nav, flags: [], timestamp: 0))
        let both = e.handle(.triggerDown(layerID: num, flags: [], timestamp: 1))
        suite.expect(both.last == .activeLayersChanged([nav, num]), "activeLayersChanged reports the new set")
        suite.expect(down(&e, j) == .replace(keyCode: key(kVK_ANSI_Keypad4), flags: []), "higher layer wins")
        suite.expect(down(&e, l) == .replace(keyCode: right, flags: []),
                     "a normal key falls through to the lower active layer")
        suite.expect(e.handle(.keyDown(keyCode: key(kVK_ANSI_T), flags: [], isRepeat: false)).count == 1,
                     "activeLayersChanged is not emitted without a change")
        let released = e.reset()
        suite.expect(released.contains(.postKey(keyCode: key(kVK_ANSI_Keypad4), flags: [], down: false))
                         && released.contains(.postKey(keyCode: right, flags: [], down: false)),
                     "reset releases every pressed output")
        suite.expect(released.last == .activeLayersChanged([]) && e.activeLayerIDs.isEmpty,
                     "reset turns every layer off")
        suite.expect(e.handle(.keyUp(keyCode: j)) == [.pass], "a release after reset passes")
    }
}

// MARK: - Import

enum KeymapImportTests {
    static func run(_ suite: TestSuite) {
        suite.run("key layers: keychron q11 import") { keychron(suite) }
        suite.run("key layers: via and vial import") { viaVial(suite) }
        suite.run("key layers: qmk keycodes") { keycodes(suite) }
    }

    private static func keychron(_ suite: TestSuite) {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/KeychronQ11Keymap.json")
        guard let data = try? Data(contentsOf: url),
              let keymap = try? KeymapImport.parse(data) else {
            suite.expect(false, "the q11 fixture parses")
            return
        }
        suite.expect(keymap.layers.count == 4, "q11 export has 4 layers")
        suite.expect(keymap.baseLayer(for: 1) == 0 && keymap.baseLayer(for: 3) == 2,
                     "base of layer 1 is layer 0 and base of layer 3 is layer 2")

        let layer = keymap.layer(1, keepBlankKeys: true)
        let assigned = Dictionary(uniqueKeysWithValues: layer.mappings.compactMap { mapping -> (UInt16, UInt16)? in
            guard case .key(let output, let modifiers, _) = mapping.output, modifiers.isEmpty else { return nil }
            return (mapping.physicalKeyCode, output)
        })
        let expected: [Int: Int] = [
            kVK_ANSI_E: kVK_PageUp, kVK_ANSI_D: kVK_PageDown, kVK_ANSI_U: kVK_Home,
            kVK_ANSI_I: kVK_UpArrow, kVK_ANSI_O: kVK_End, kVK_ANSI_H: kVK_Delete,
            kVK_ANSI_J: kVK_LeftArrow, kVK_ANSI_K: kVK_DownArrow, kVK_ANSI_L: kVK_RightArrow,
            kVK_ANSI_N: kVK_ForwardDelete,
        ]
        suite.expect(assigned == Dictionary(uniqueKeysWithValues: expected.map { (key($0), key($1)) }),
                     "q11 layer 1 maps e d u i o h j k l n exactly as on the keyboard: \(assigned)")
        let blank = Set(layer.mappings.filter { $0.output == .blocked }.map(\.physicalKeyCode))
        suite.expect([kVK_ANSI_Q, kVK_ANSI_A, kVK_ANSI_Z, kVK_ANSI_1, kVK_ANSI_Grave].allSatisfy { blank.contains(key($0)) },
                     "q11 layer 1 with keepBlank blanks q, a, z and the number row")
        let touched = Set(layer.mappings.map(\.physicalKeyCode))
        suite.expect(![kVK_Shift, kVK_Control, kVK_Space, kVK_PageUp, kVK_Home, kVK_LeftArrow, kVK_Return]
                        .contains { touched.contains(key($0)) },
                     "q11 layer 1 keeps modifiers, space and the nav cluster normal")
        suite.expect(Set(layer.mappings.map(\.physicalKeyCode)).count == layer.mappings.count,
                     "each physical key is imported once")
        suite.expect(layer.layerKeyCount == 2, "q11 layer 1 reports 2 layer keys")
        let functionSkips = layer.skipped.filter { $0.reason == .functionKey }.count
        suite.expect(functionSkips == 12 && layer.skipped.count == 14,
                     "q11 layer 1 skips the top row as function keys and two vendor keys: \(layer.skipped)")
        suite.expect(!layer.mappings.contains { mapping in
            if case .key(let output, _, _) = mapping.output { return !KeyLayerKeys.canBeOutput(output) }
            return false
        }, "no function key is ever an output")

        let normal = keymap.layer(1, keepBlankKeys: false)
        suite.expect(!normal.mappings.contains { $0.output == .blocked } && normal.mappings.count == 10,
                     "q11 layer 1 with makeNormal has only the ten assigned keys")
    }

    private static func viaVial(_ suite: TestSuite) {
        let via = """
        {"name":"Test","vendorProductId":1,"macros":[],
         "layers":[["KC_ESC","KC_J","MO(1)","KC_A","KC_SPC",""],
                   ["KC_TRNS","KC_LEFT","KC_TRNS","LCTL(KC_C)","KC_NO","KC_TRNS"]]}
        """
        let viaLayer = (try? KeymapImport.parse(Data(via.utf8)))?.layer(1, keepBlankKeys: true)
        suite.expect(viaLayer?.mappings == [
            LayerMapping(physicalKeyCode: key(kVK_ANSI_J), output: .key(keyCode: key(kVK_LeftArrow), modifiers: [], exact: false)),
            LayerMapping(physicalKeyCode: key(kVK_ANSI_A), output: .key(keyCode: key(kVK_ANSI_C), modifiers: [.control], exact: false)),
            LayerMapping(physicalKeyCode: key(kVK_Space), output: .blocked),
        ], "via backup with names parses into the same mappings")
        suite.expect(viaLayer?.layerKeyCount == 1, "via layer key is counted")

        let vial = """
        {"version":1,"uid":1,"vial_protocol":6,"via_protocol":9,
         "layout":[[["KC_J",-1,"LT1(KC_SPACE)"],["KC_K","KC_LSFT","KC_H"]],
                   [["KC_LEFT",-1,"KC_TRNS"],["LSFT(KC_DOWN)","KC_NO","KC_F5"]]]}
        """
        let vialLayer = (try? KeymapImport.parse(Data(vial.utf8)))?.layer(1, keepBlankKeys: true)
        suite.expect(vialLayer?.mappings.first?.output
                         == .key(keyCode: key(kVK_LeftArrow), modifiers: [], exact: false),
                     "vial layout maps j to left")
        suite.expect(vialLayer?.mappings.contains {
            $0.physicalKeyCode == key(kVK_ANSI_K)
                && $0.output == .key(keyCode: key(kVK_DownArrow), modifiers: [.shift], exact: false)
        } == true, "vial mod-wrapped keys keep their modifier")
        suite.expect(vialLayer?.mappings.contains { $0.physicalKeyCode == key(kVK_Shift) } == false,
                     "a blank on a modifier is not imported")
        suite.expect(vialLayer?.skipped == [KeymapImport.Skip(position: 5, reason: .functionKey)],
                     "vial function keys are skipped")
        suite.expect(vialLayer?.layerKeyCount == 1, "vial LT1 counts as a layer key")

        for garbage in ["{", "[]", "{\"layers\":[[\"KC_A\"]]}", "{\"name\":1}"] {
            suite.expect((try? KeymapImport.parse(Data(garbage.utf8))) == nil,
                         "garbage json throws, never crashes: \(garbage)")
        }
    }

    private static func keycodes(_ suite: TestSuite) {
        suite.expect(KeymapImport.decode(value: 0x5221, newNumbering: true) == .layerKey(layer: 1), "MO(1) new")
        suite.expect(KeymapImport.decode(value: 0x5101, newNumbering: false) == .layerKey(layer: 1), "MO(1) old")
        suite.expect(KeymapImport.decode(value: 0x52C2, newNumbering: true) == .layerKey(layer: 2), "TT(2) new")
        suite.expect(KeymapImport.decode(value: 0x4120, newNumbering: true) == .layerKey(layer: 1), "LT(1, KC_A)")
        suite.expect(KeymapImport.decode(value: 0x0106, newNumbering: true)
                         == .key(usage: 0x06, modifiers: [.control]), "LCTL(KC_C)")
        suite.expect(KeymapImport.decode(value: 0x0A06, newNumbering: true)
                         == .key(usage: 0x06, modifiers: [.shift, .command]), "LSG(KC_C)")
        suite.expect(KeymapImport.decode(value: 0xA8, newNumbering: true) == .functionKey,
                     "QMK media codes are not HID usages")
        suite.expect(KeymapImport.decode(value: 0x3A, newNumbering: true) == .functionKey, "F1")
        suite.expect(KeymapImport.usesNewNumbering([0x5221, 4]), "new numbering detected")
        suite.expect(!KeymapImport.usesNewNumbering([0x5101, 4]), "old numbering detected")
        suite.expect(KeymapImport.usesNewNumbering([4, 5]), "no layer keys defaults to new numbering")
        suite.expect(!KeymapImport.usesNewNumbering([0x5200, 0x5101]),
                     "old DF(0) next to old MO(1) still reads as old numbering")
        suite.expect(!KeyLayerKeys.canBeOutput(key(kVK_Control)), "a modifier is never an output")
        suite.expect(KeymapImport.decode(name: "MT(MOD_LCTL | MOD_LSFT,KC_A)", newNumbering: true) == .unsupported,
                     "mod-tap is not imported")
        suite.expect(KeymapImport.decode(name: "_______", newNumbering: true) == .transparent, "_______")
        suite.expect(KeymapImport.decode(name: "XXXXXXX", newNumbering: true) == .none, "XXXXXXX")
        suite.expect(KeymapImport.decode(name: "0x5221", newNumbering: true) == .layerKey(layer: 1), "hex fallback")
    }
}

// MARK: - Mapping table, presets and geometry

enum KeyLayerSupportTests {
    static func run(_ suite: TestSuite) {
        suite.run("key layers: hid mapping table") { mapping(suite) }
        suite.run("key layers: presets") { presets(suite) }
        suite.run("key layers: keyboard geometry") { geometry(suite) }
        suite.run("key layers: app pauses") { appPauses(suite) }
    }

    private static func report(_ tables: [[SuperKeyMapping]]) -> String {
        tables.enumerated().map { index, table in
            let entries = table.map {
                "{HIDKeyboardModifierMappingDst=\($0.destination);HIDKeyboardModifierMappingSrc=\($0.source);}"
            }.joined(separator: ",")
            return "0x10000\(index) UserKeyMapping (\(entries))"
        }.joined(separator: "\n")
    }

    private static func mapping(_ suite: TestSuite) {
        var two = KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys)
        two.layers.append(KeyLayer(name: "Num", trigger: LayerTrigger(keyCode: key(kVK_RightOption), scope: .all)))
        let requests = KeyLayerHIDMappingSupport.requests(for: two, widenScopes: false)
        suite.expect(requests.map(\.source) == [0x700000039, 0x7000000E6] && requests.map(\.scope) == [.builtIn, .all],
                     "requests follow layer order with each layer key's scope")
        suite.expect(KeyLayerHIDMappingSupport.requests(for: two, widenScopes: true).allSatisfy { $0.scope == .all },
                     "while the super key is on every scope widens to all keyboards")

        let superKey = SuperKeyMapping(source: 0x7000000E7, destination: SuperKeySupport.triggerUsage)
        let pushToTalk = SuperKeyMapping(source: 0x7000000E2, destination: 0x70000006F) // something else's F20
        let assigned = KeyLayerHIDMappingSupport.assign(requests, foreign: [superKey, pushToTalk])
        suite.expect(assigned.map(\.entry.destination) == [0x70000006E, 0x70000006C],
                     "destinations skip F18 and any destination another mapping already uses")
        suite.expect(KeyLayerHIDMappingSupport.assign(requests, foreign: []).first?.entry.destination == 0x70000006F,
                     "F20 is taken first: no Apple keyboard has it")
        suite.expect(!KeyLayerHIDMappingSupport.destinations.contains { $0.usage == SuperKeySupport.triggerUsage },
                     "the super key's F18 is never a layer destination")

        let ours = SuperKeyMapping(source: 0x700000039, destination: 0x70000006F)
        suite.expect(KeyLayerHIDMappingSupport.foreignMappings(in: report([[superKey, ours], [superKey]]), owned: [ours])
                         == .consistent([superKey]),
                     "keyboards that differ only by our scoped entries read as consistent")
        suite.expect(KeyLayerHIDMappingSupport.foreignMappings(in: report([[pushToTalk]]), owned: [ours])
                         == .consistent([pushToTalk]),
                     "an entry to a layer destination we never wrote is someone else's")
        suite.expect(KeyLayerHIDMappingSupport.foreignMappings(in: report([[superKey], []]), owned: []) == .inconsistent,
                     "keyboards with different foreign entries are refused")
        suite.expect(KeyLayerHIDMappingSupport.foreignMappings(in: "", owned: []) == .noKeyboard, "no keyboard yet")
        let neverSet = report([[superKey]]) + "\n0x200000 UserKeyMapping   (null)"
        suite.expect(KeyLayerHIDMappingSupport.foreignMappings(in: neverSet, owned: []) == .consistent([superKey]),
                     "a keyboard reporting (null) has never been set and does not block a write")
        suite.expect(SuperKeySupport.mappingTables("0x1 UserKeyMapping   (null)", property: "UserKeyMapping") == [[]],
                     "when every keyboard is never-set it still counts as one empty table")

        let capsSuperKey = SuperKeyMapping(source: 0x700000039, destination: SuperKeySupport.triggerUsage)
        suite.expect(KeyLayerHIDMappingSupport.conflictingSources(requests, foreign: [capsSuperKey]) == [0x700000039],
                     "a layer key the super key already maps is a conflict")

        let entries = assigned.map(\.entry)
        let tables = KeyLayerHIDMappingSupport.tables(foreign: [superKey], entries: entries)
        suite.expect(tables.all == [superKey, entries[1].mapping]
                         && tables.builtIn == [superKey, entries[1].mapping, entries[0].mapping],
                     "built-in entries only reach the built-in table; foreign entries stay everywhere")
        suite.expect(KeyLayerHIDMappingSupport.reportConfirms(report([tables.builtIn, tables.all]), tables: tables),
                     "a built-in and an external keyboard with their tables confirm")
        suite.expect(!KeyLayerHIDMappingSupport.reportConfirms(report([tables.all]), tables: tables),
                     "with no keyboard holding the built-in table it does not confirm")
        suite.expect(!KeyLayerHIDMappingSupport.reportConfirms(report([[superKey]]), tables: tables),
                     "a keyboard missing our entries does not confirm")
        suite.expect(KeyLayerHIDMappingSupport.widenedBuiltIn(entries).allSatisfy { $0.scope == .all },
                     "a Mac without a built-in keyboard widens built-in layer keys to all")
        let owned = [KeyLayerOwnedEntry(mapping: ours, layerID: UUID()), KeyLayerOwnedEntry(mapping: superKey, layerID: nil)]
        suite.expect(KeyLayerHIDMappingSupport.decodeOwned(KeyLayerHIDMappingSupport.encodeOwned(owned)) == owned,
                     "owned entries round trip through defaults, with and without a layer")
    }

    private static func appPauses(_ suite: TestSuite) {
        let list = ["com.microsoft.rdc.macos", "org.deskflow.deskflow"]
        let open: Set = ["org.deskflow.deskflow"]
        suite.expect(KeyLayerAppPause.reason(exceptions: list, whileOpen: open, frontmost: ["com.microsoft.rdc.macos"],
                                             running: [["com.microsoft.rdc.macos"]]) == .inFront,
                     "a remote desktop app in front pauses layers")
        suite.expect(KeyLayerAppPause.reason(exceptions: list, whileOpen: open, frontmost: ["com.apple.Safari"],
                                             running: [["com.microsoft.rdc.macos"], ["com.apple.Safari"]]) == nil,
                     "the same app in the background does not")
        suite.expect(KeyLayerAppPause.reason(exceptions: list, whileOpen: open, frontmost: ["com.apple.Safari"],
                                             running: [["org.deskflow.deskflow"], ["com.apple.Safari"]]) == .open,
                     "a keyboard-sharing app set to while open pauses from the background")
        suite.expect(KeyLayerAppPause.reason(exceptions: [], whileOpen: open, frontmost: ["org.deskflow.deskflow"],
                                             running: [["org.deskflow.deskflow"]]) == nil,
                     "a while-open mark for an app no longer listed does nothing")
    }

    private static func presets(_ suite: TestSuite) {
        let base = KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys)
        let added = KeyLayerPreset.navigationIJKL.applying(to: base, name: "Nav")
        suite.expect(added.layers.count == 2 && added.layers[0] == base.layers[0],
                     "applying a preset adds a layer and never edits existing ones")
        suite.expect(added.layers[1].trigger?.keyCode == key(kVK_RightOption),
                     "a preset takes the first free layer key")
        let layer = added.layers[1]
        suite.expect(layer.mapping(for: key(kVK_ANSI_J))?.output
                         == .key(keyCode: key(kVK_LeftArrow), modifiers: [], exact: false)
                         && layer.mapping(for: key(kVK_ANSI_S))?.output
                             == .key(keyCode: key(kVK_Home), modifiers: [], exact: false)
                         && layer.mapping(for: key(kVK_ANSI_F))?.output
                             == .key(keyCode: key(kVK_End), modifiers: [], exact: false)
                         && layer.mappings.count == 12,
                     "ijkl preset maps the twelve navigation keys, with Home and End on both hands")
        var full = base
        for keyCode in KeyLayerPresets.preferredTriggers.dropFirst() {
            full.layers.append(KeyLayer(name: "x", trigger: LayerTrigger(keyCode: keyCode, scope: .builtIn)))
        }
        suite.expect(KeyLayerPreset.arrowsHJKL.applying(to: full, name: "Vim").layers.last?.trigger == nil,
                     "preset whose layer keys are all taken gets no key")
    }

    private static func geometry(_ suite: TestSuite) {
        for kind in [KeyboardLayoutKind.ansi, .iso, .jis] { layout(suite, kind) }
        let iso = Set(KeyboardLayoutGeometry.macBook(.iso).map(\.keyCode))
        let jis = Set(KeyboardLayoutGeometry.macBook(.jis).map(\.keyCode))
        suite.expect(iso.contains(key(kVK_ISO_Section)) && iso.contains(key(kVK_ANSI_Grave)),
                     "iso draws the section key and the key left of z")
        suite.expect([kVK_JIS_Yen, kVK_JIS_Underscore, kVK_JIS_Eisu, kVK_JIS_Kana].allSatisfy { jis.contains(key($0)) },
                     "jis draws yen, underscore, eisu and kana")
    }

    private static func layout(_ suite: TestSuite, _ kind: KeyboardLayoutKind) {
        let caps = KeyboardLayoutGeometry.macBook(kind)
        suite.expect(Set(caps.map(\.keyCode)).count == caps.count, "\(kind): every key appears once")
        var overlaps = false
        for (i, a) in caps.enumerated() {
            for b in caps[(i + 1)...] where a.frame.insetBy(dx: 0.01, dy: 0.01).intersects(b.frame) { overlaps = true }
        }
        suite.expect(!overlaps, "\(kind): no two keys overlap")
        suite.expect(caps.allSatisfy { $0.frame.maxX <= KeyboardLayoutGeometry.width + 0.001
                                       && $0.frame.maxY <= KeyboardLayoutGeometry.height + 0.001 },
                     "\(kind): every key fits the board")
        let expected = kind == .jis ? [KeyLayerKeys.capsLock, key(kVK_RightCommand)]  // JIS has no right Option
            : [KeyLayerKeys.capsLock, key(kVK_RightOption), key(kVK_RightCommand)]
        suite.expect(expected
                         .allSatisfy { keyCode in caps.contains { $0.keyCode == keyCode } },
                     "\(kind): the layer keys a MacBook has are drawn")
        suite.expect(!caps.contains { [kVK_F1, kVK_F5, kVK_F12].contains(Int($0.keyCode)) },
                     "\(kind): the function row is not drawn")
    }
}

// MARK: - Regressions and edge cases (refactor audit)

enum KeyLayerEdgeCaseTests {
    typealias E = KeyLayerEngineTests
    static let ms: UInt64 = 1_000_000
    static let escape = LayerOutput.key(keyCode: key(kVK_Escape), modifiers: [], exact: false)

    static func run(_ suite: TestSuite) {
        suite.run("key layers: engine edge cases") { engine(suite) }
        suite.run("key layers: model edge cases") { model(suite) }
        suite.run("key layers: storage tolerance") { storage(suite) }
        suite.run("key layers: import edge cases") { importer(suite) }
        suite.run("key layers: mapping table edge cases") { mapping(suite) }
        suite.run("key layers: sync plan") { plan(suite) }
        suite.run("key layers: strings contract") { strings(suite) }
    }

    private static func down(_ e: inout KeyLayerEngine, _ code: UInt16, _ flags: GlobalShortcutModifiers = [],
                             repeat isRepeat: Bool = false) -> KeyLayerEngine.Decision {
        e.handle(.keyDown(keyCode: code, flags: flags, isRepeat: isRepeat))[0]
    }

    private static func tap(_ e: inout KeyLayerEngine, at start: UInt64, flags: GlobalShortcutModifiers = [])
        -> [KeyLayerEngine.Decision] {
        _ = e.handle(.triggerDown(layerID: E.nav, flags: flags, timestamp: start * ms))
        return e.handle(.triggerUp(layerID: E.nav, timestamp: (start + 50) * ms))
    }

    private static func posts(_ decisions: [KeyLayerEngine.Decision]) -> Int {
        decisions.filter { if case .postKey = $0 { return true }; return false }.count
    }

    private static func engine(_ suite: TestSuite) {
        var held = E.engine([E.navLayer()])
        _ = held.handle(.triggerDown(layerID: E.nav, flags: [], timestamp: 0))
        suite.expect(held.toggleLock(E.nav) == [.activeLayersChanged([E.nav])] && held.lockedLayerIDs == [E.nav],
                     "a menu lock while the layer key is held is reported, so the pill appears")

        var toggle = E.engine([E.navLayer(mode: .toggle, tap: escape)])
        suite.expect(posts(tap(&toggle, at: 0)) == 0 && toggle.activeLayerIDs == [E.nav],
                     "toggle mode ignores the tap action")
        var shiftToggle = E.engine([E.navLayer(mode: .toggle)])
        let shifted = tap(&shiftToggle, at: 0, flags: [.shift])
        suite.expect(!shifted.contains(.toggleCapsLock) && shiftToggle.activeLayerIDs == [E.nav],
                     "shift + caps in toggle mode toggles the layer, not caps lock")

        var double = E.engine([E.navLayer(mode: .holdDoubleTapToLock, tap: escape)])
        suite.expect(posts(tap(&double, at: 0)) == 2, "the first tap of a double tap sends the tap action")
        suite.expect(posts(tap(&double, at: 150)) == 0 && double.lockedLayerIDs == [E.nav],
                     "the second tap locks without sending it")
        suite.expect(posts(tap(&double, at: 5_000)) == 0 && double.activeLayerIDs.isEmpty,
                     "the unlocking tap sends nothing")
        var slow = E.engine([E.navLayer(mode: .holdDoubleTapToLock, tap: escape)])
        _ = tap(&slow, at: 0)
        suite.expect(posts(tap(&slow, at: 500)) == 2 && slow.lockedLayerIDs.isEmpty,
                     "taps further apart than twice the tap term don't lock")

        var mods = E.engine([E.navLayer(tap: escape)])
        _ = mods.handle(.triggerDown(layerID: E.nav, flags: [.command], timestamp: 0))
        suite.expect(mods.handle(.triggerUp(layerID: E.nav, timestamp: 50 * ms)).contains(
            .postKey(keyCode: key(kVK_Escape), flags: [.command], down: true)),
                     "a tap action merges modifiers held at the press")
        var interrupted = E.engine([E.navLayer(tap: escape)])
        _ = interrupted.handle(.triggerDown(layerID: E.nav, flags: [], timestamp: 0))
        _ = interrupted.handle(.modifiersChanged)
        suite.expect(posts(interrupted.handle(.triggerUp(layerID: E.nav, timestamp: 50 * ms))) == 0,
                     "a modifier change during the hold cancels the tap")
        var backwards = E.engine([E.navLayer(tap: escape)])
        _ = backwards.handle(.triggerDown(layerID: E.nav, flags: [], timestamp: 1_000 * ms))
        suite.expect(posts(backwards.handle(.triggerUp(layerID: E.nav, timestamp: 900 * ms))) == 0,
                     "a clock that runs backwards is not a tap")
        var unknown = E.engine([E.navLayer()])
        suite.expect(unknown.handle(.triggerDown(layerID: UUID(), flags: [], timestamp: 0)) == [.swallow]
                         && unknown.handle(.triggerUp(layerID: E.nav, timestamp: 0)) == [.swallow],
                     "unknown or never-pressed layer keys are swallowed without a layer change")

        var hyper = E.engine([E.navLayer(unset: [.control, .option])])
        _ = hyper.handle(.triggerDown(layerID: E.nav, flags: [], timestamp: 0))
        _ = down(&hyper, E.q)
        _ = hyper.handle(.triggerUp(layerID: E.nav, timestamp: 900 * ms))
        suite.expect(down(&hyper, E.q, [.shift], repeat: true) == .replace(keyCode: E.q, flags: [.control, .option, .shift]),
                     "a blank key keeps the added modifiers through repeats after the layer key is up")
        suite.expect(hyper.handle(.keyUp(keyCode: E.q)) == [.replace(keyCode: E.q, flags: [.control, .option, .shift])],
                     "and releases with them")
        suite.expect(down(&hyper, key(kVK_Shift)) == .pass, "a modifier key itself is never given modifiers")

        var exact = E.engine([E.navLayer()])
        _ = exact.handle(.triggerDown(layerID: E.nav, flags: [], timestamp: 0))
        _ = down(&exact, key(kVK_ANSI_O))
        suite.expect(down(&exact, key(kVK_ANSI_O), [.shift, .option], repeat: true)
                         == .replace(keyCode: key(kVK_End), flags: [.command]),
                     "an exact output ignores modifiers pressed during repeat")

        var locked = E.engine([E.navLayer()])
        _ = locked.toggleLock(E.nav)
        suite.expect(locked.reset() == [.activeLayersChanged([])] && locked.lockedLayerIDs.isEmpty,
                     "reset unlocks a locked layer")
        var idle = E.engine([E.navLayer()])
        suite.expect(idle.reset().isEmpty, "reset on an idle engine does nothing")
    }

    private static func model(_ suite: TestSuite) {
        let space = key(kVK_Space), k = key(kVK_ANSI_K)
        let bad = KeyLayer(name: "Bad", trigger: LayerTrigger(keyCode: space, scope: .builtIn))
        let good = KeyLayer(name: "Good", trigger: LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .builtIn),
                            mappings: [LayerMapping(physicalKeyCode: k, output: .key(keyCode: space, modifiers: [], exact: false)),
                                       LayerMapping(physicalKeyCode: space, output: .key(keyCode: key(kVK_LeftArrow),
                                                                                         modifiers: [], exact: false))])
        let cleaned = KeyLayerConfiguration.sanitized(KeyLayerConfiguration(layers: [bad, good]))
        suite.expect(cleaned.layers[0].trigger == nil && cleaned.layers[1].mappings.count == 2,
                     "a dropped invalid layer key doesn't strip that key's mappings elsewhere")
        suite.expect(KeyLayerConfiguration.sanitized(cleaned) == cleaned, "sanitize is idempotent")
        var badTap = good
        badTap.tapAction = .key(keyCode: KeyLayerKeys.capsLock, modifiers: [], exact: false)
        suite.expect(KeyLayerConfiguration.sanitized(KeyLayerConfiguration(layers: [badTap])).layers[0].tapAction == nil,
                     "sanitize drops a tap action that can't be sent")

        let builtIn = KeyLayer(name: "A", trigger: LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .builtIn))
        let external = KeyLayer(name: "B", trigger: LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .external))
        let pair = KeyLayerConfiguration(layers: [builtIn, external])
        suite.expect(pair.allowedScopes(for: builtIn.id) == [.builtIn],
                     "a scope that would overlap another layer on the same key isn't offered")
        suite.expect(!pair.triggerChoices(for: builtIn.id, candidates: KeyLayerKeys.layerKeyChoices).isEmpty
                         && !pair.triggerChoices(for: KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys).layers[0].id,
                                                 candidates: [KeyLayerKeys.capsLock]).contains(KeyLayerKeys.capsLock),
                     "a layer key held on overlapping keyboards isn't offered to another layer")
        var mapped = builtIn
        mapped.setOutput(.blocked, for: key(kVK_RightOption))
        suite.expect(mapped.settingTrigger(key(kVK_RightOption)).mapping(for: key(kVK_RightOption)) == nil
                         && mapped.settingTrigger(key(kVK_RightOption)).trigger?.scope == .builtIn,
                     "a new layer key keeps the scope and loses its own mapping")
        let combined = pair.combiningSuperKey(keyCode: KeyLayerKeys.capsLock, modifiers: [.control, .command])
        suite.expect(combined.layers.allSatisfy { $0.unsetKeyModifiers == [.control, .command] },
                     "combining gives every layer on the Super key's key its modifiers")
        let appended = KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys).appending(KeyLayer(name: "New", trigger: nil))
        suite.expect(appended.layers.last?.trigger?.keyCode == key(kVK_RightOption) && appended.layers.last?.colorIndex == 1,
                     "an appended layer takes the next free key and colour")
        let chosen = KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys).appending(
            KeyLayer(name: "Imported", trigger: LayerTrigger(keyCode: key(kVK_RightCommand), scope: .builtIn)))
        suite.expect(chosen.layers.last?.trigger?.keyCode == key(kVK_RightCommand),
                     "an appended layer keeps a layer key chosen for it")
        suite.expect(KeyLayerConfiguration.makeDefault(name: "Navigazione", keyboardKeys: ansiKeys).layers[0].name == "Navigazione",
                     "the default layer takes the localized name it is given")
        suite.expect(KeyLayerAppPause.updatingWhileOpen(["gone", "b"], exceptions: ["a", "b"], app: "a", open: true)
                         == ["a", "b"]
                         && KeyLayerAppPause.updatingWhileOpen(["a"], exceptions: ["a"], app: "a", open: false).isEmpty
                         && KeyLayerAppPause.updatingWhileOpen([], exceptions: [], app: "x", open: true).isEmpty,
                     "the while-open list stays sorted, drops stale apps and only holds listed ones")
        suite.expect(KeyLayerAppPause.reason(exceptions: ["a", "b"], whileOpen: ["b"], frontmost: ["a"],
                                             running: [["a"], ["b"]]) == .open
                         && KeyLayerAppPause.reason(exceptions: ["/bin/x"], whileOpen: [], frontmost: ["id", "/bin/x"],
                                                    running: []) == .inFront,
                     "an open app outranks a front one; a listed path matches the front app")
    }

    private static func storage(_ suite: TestSuite) {
        let goodID = UUID().uuidString
        let mixed = """
        {"layers":[{"id":"\(goodID)","name":"Keep","mappings":[{"key":38,"output":{"kind":"blocked"}},{"key":"x"}]},
                   {"id":"\(UUID().uuidString)","name":5},
                   {"id":"not-a-uuid","name":"Drop"}],
         "tapTermMilliseconds":5}
        """
        let decoded = KeyLayerStorage.decode(mixed)
        suite.expect(decoded?.layers.count == 1 && decoded?.layers[0].mappings.count == 1,
                     "one malformed layer or mapping doesn't wipe the rest")
        suite.expect(decoded?.tapTermMilliseconds == 120, "a stored tap term is clamped")
        let sparse = KeyLayerStorage.decode("""
        {"layers":[{"id":"\(goodID)","trigger":{"keyCode":57},"tapAction":{"kind":"later"}}]}
        """)
        suite.expect(sparse?.layers.first.map { $0.trigger == nil && $0.mode == .hold && $0.tapAction == nil
                                                && $0.mappings.isEmpty && $0.name.isEmpty } == true
                         && sparse?.tapTermMilliseconds == 200,
                     "missing fields fall back to defaults instead of failing the layer")
        let defaults = UserDefaults(suiteName: "com.vorssaint.tests.keyLayers")!
        let configuration = KeyLayerConfiguration(layers: [KeyLayerModelTests.sampleLayer()])
        KeyLayerStorage.save(configuration, to: defaults)
        suite.expect(KeyLayerStorage.load(from: defaults, defaultName: "Navigation", keyboardKeys: ansiKeys) == configuration, "save then load returns the same configuration")
        defaults.removeObject(forKey: DefaultsKey.keyLayersConfiguration)
    }

    private static func importer(_ suite: TestSuite) {
        let old = """
        {"keymap":[[{"row":0,"col":1,"val":20737},{"row":0,"col":0,"val":13}],
                   [{"row":0,"col":1,"val":1},{"row":0,"col":0,"val":80}]]}
        """
        let oldLayer = (try? KeymapImport.parse(Data(old.utf8)))?.layer(1, keepBlankKeys: true)
        suite.expect(oldLayer?.layerKeyCount == 1 && oldLayer?.mappings.first?.output
                         == .key(keyCode: key(kVK_LeftArrow), modifiers: [], exact: false),
                     "an old-numbering keychron file imports, whatever the entry order")
        suite.expect(KeymapImport.decode(value: 0x5301, newNumbering: false) == .layerKey(layer: 1)
                         && KeymapImport.decode(value: 0x5801, newNumbering: false) == .layerKey(layer: 1)
                         && KeymapImport.decode(value: 0x5101, newNumbering: true) == .unsupported,
                     "old TG and TT decode; old values are unsupported under new numbering")
        let vialOld = """
        {"vial_protocol":5,"layout":[[["KC_J","0x5101"]],[["KC_LEFT","KC_TRNS"]]]}
        """
        suite.expect((try? KeymapImport.parse(Data(vialOld.utf8)))?.layer(1, keepBlankKeys: false).layerKeyCount == 1,
                     "vial protocol 5 reads hex layer keys with old numbering")
        let lt = """
        {"layers":[["LT(1,KC_SPC)","KC_J"],["KC_ESC","KC_LEFT"]]}
        """
        let ltLayer = (try? KeymapImport.parse(Data(lt.utf8)))?.layer(1, keepBlankKeys: true)
        suite.expect(ltLayer?.mappings.count == 1 && ltLayer?.skipped.isEmpty == true && ltLayer?.layerKeyCount == 1,
                     "a layer-tap key on the base is a layer key, not a position to map")
        suite.expect(KeymapImport.decode(value: 0x1106, newNumbering: true) == .key(usage: 0x06, modifiers: [.control])
                         && KeymapImport.decode(name: "LCTL(LSFT(KC_A))", newNumbering: true)
                             == .key(usage: 0x04, modifiers: [.control, .shift])
                         && KeymapImport.decode(name: "LCTL(KC_F1)", newNumbering: true) == .functionKey
                         && KeymapImport.decode(name: "MO(x)", newNumbering: true) == .unsupported,
                     "modifier masks and wrappers decode; function keys stay function keys")
        let duplicates = """
        {"layers":[["KC_SPC","KC_SPC","KC_A"],["KC_NO","KC_ENT","KC_A"]]}
        """
        let dupLayer = (try? KeymapImport.parse(Data(duplicates.utf8)))?.layer(1, keepBlankKeys: true)
        suite.expect(dupLayer?.mappings == [LayerMapping(physicalKeyCode: key(kVK_Space),
                                                         output: .key(keyCode: key(kVK_Return), modifiers: [], exact: false))],
                     "a real mapping beats a blank on a duplicate key; a key mapped to itself is skipped")
        suite.expect((try? KeymapImport.parse(Data(duplicates.utf8)))?.layer(9, keepBlankKeys: true).mappings.isEmpty == true,
                     "a layer past the end imports nothing")
    }

    private static func mapping(_ suite: TestSuite) {
        let layerA = UUID(), layerB = UUID()
        let configuration = KeyLayerConfiguration(layers: [
            KeyLayer(id: layerA, name: "A", trigger: LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .builtIn)),
            KeyLayer(id: layerB, name: "B", trigger: LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .external)),
        ])
        let leftovers = [
            KeyLayerOwnedEntry(mapping: SuperKeyMapping(source: 0x700000039, destination: 0x70000006F), layerID: layerA),
            KeyLayerOwnedEntry(mapping: SuperKeyMapping(source: 0x700000039, destination: 0x70000006E), layerID: layerB),
            KeyLayerOwnedEntry(mapping: SuperKeyMapping(source: 0x7000000E7, destination: SuperKeySupport.triggerUsage),
                               layerID: nil),
        ]
        suite.expect(KeyLayerHIDMappingSupport.layerKeyCodes(owned: leftovers, configuration: configuration)
                         == [key(kVK_F20): layerA, key(kVK_F19): layerB],
                     "leftover entries map to the right layer when two layers share a key")
        suite.expect(KeyLayerHIDMappingSupport.decodeOwned(nil).isEmpty
                         && KeyLayerHIDMappingSupport.decodeOwned("1:2,junk,3,4:x,5:6:7,-1:2,8:9,").count == 2
                         && KeyLayerHIDMappingSupport.encodeOwned([]).isEmpty,
                     "malformed owned records are skipped")
        let manyLayers = KeyLayerConfiguration(layers: KeyLayerKeys.layerKeyChoices.prefix(9).map {
            KeyLayer(name: "x", trigger: LayerTrigger(keyCode: $0, scope: .all))
        })
        suite.expect(KeyLayerHIDMappingSupport.requests(for: manyLayers, widenScopes: false).count
                         == KeyLayerHIDMappingSupport.maximumLayerKeys,
                     "no more layer keys are requested than there are spare destinations")
        suite.expect(KeyLayerKeys.layerKeyChoices.allSatisfy { KeyLayerHIDMappingSupport.usage(forKeyCode: $0) != nil },
                     "every offered layer key has a HID usage")
        let superKey = SuperKeyMapping(source: 0x7000000E7, destination: SuperKeySupport.triggerUsage)
        let setAndEmpty = "0x1 UserKeyMapping (\n{HIDKeyboardModifierMappingDst=\(superKey.destination);HIDKeyboardModifierMappingSrc=\(superKey.source);}\n)\n0x2 UserKeyMapping (\n)"
        suite.expect(KeyLayerHIDMappingSupport.foreignMappings(in: setAndEmpty, owned: []) == .inconsistent,
                     "a keyboard explicitly set empty still disagrees")
    }

    private static func plan(_ suite: TestSuite) {
        let stored = KeyLayerConfiguration.makeDefault(name: "Navigation", keyboardKeys: ansiKeys)
        let superKeyOn = KeyLayerSyncPlan.make(stored: stored, superKeyOn: true, superKeyCode: KeyLayerKeys.capsLock,
                                               superKeyMappingMayExist: true)
        suite.expect(superKeyOn.superKeyConflicts == [KeyLayerKeys.capsLock]
                         && superKeyOn.configuration.layers[0].trigger == nil && superKeyOn.requests.isEmpty,
                     "the Super key's own key comes off every layer while it is on")
        let lingering = KeyLayerSyncPlan.make(stored: stored, superKeyOn: false, superKeyCode: KeyLayerKeys.capsLock,
                                              superKeyMappingMayExist: true)
        suite.expect(lingering.widenScopes && lingering.superKeyConflicts.isEmpty
                         && lingering.requests.allSatisfy { $0.scope == .all },
                     "a Super key mapping that may still exist widens layer keys without a conflict")
        let off = KeyLayerSyncPlan.make(stored: stored, superKeyOn: false, superKeyCode: KeyLayerKeys.capsLock,
                                        superKeyMappingMayExist: false)
        suite.expect(!off.widenScopes && off.configuration == stored && off.settledStatus == .running,
                     "with the Super key off nothing changes")
        let id = stored.layers[0].id
        let applied = off.outcome(of: .applied([id: key(kVK_F20)]), leftover: [:])
        suite.expect(applied == .init(status: .running, capturing: true, triggerLayers: [key(kVK_F20): id], retry: false),
                     "an applied write captures its layer keys")
        suite.expect(off.outcome(of: .noKeyboard, leftover: [:]) == .init(status: .waitingForKeyboard, capturing: false,
                                                                           triggerLayers: [:], retry: true),
                     "no keyboard yet retries")
        suite.expect(off.outcome(of: .inconsistent, leftover: [key(kVK_F20): id])
                         == .init(status: .inconsistentKeyboards, capturing: true, triggerLayers: [key(kVK_F20): id],
                                  retry: false),
                     "leftover entries keep working as layer keys after a failed write")
        suite.expect(superKeyOn.outcome(of: .conflict([0x7000000E6]), leftover: [:]).status
                         == .conflict([key(kVK_RightOption), KeyLayerKeys.capsLock]),
                     "a conflict names the refused keys and the Super key's")
        suite.expect(KeyLayersStatus.conflict([]).isSettled && !KeyLayersStatus.systemRefused.isSettled,
                     "only running and conflict count as settled")
    }

    private static func strings(_ suite: TestSuite) {
        for language in AppLanguage.allCases {
            let text = FeatureStrings.keyLayers(language)
            let all = Mirror(reflecting: text).children.compactMap { $0.value as? String }
            suite.expect(!all.contains { $0.contains("—") }, "\(language): no em-dashes")
            suite.expect(text.searchKeywords.allSatisfy { !$0.isEmpty }, "\(language): search keywords are filled")
            for (field, specifiers) in [(text.statusConflictFormat, ["%@"]), (text.superKeyConflictFormat, ["%@"]),
                                        (text.newLayerNameFormat, ["%d"]), (text.importLayerKeysFormat, ["%d"]),
                                        (text.importSummaryFormat, ["%1$d", "%2$d", "%3$d"]),
                                        (text.deleteConfirmMessageFormat, ["%@"]), (text.leftKeyFormat, ["%@"]),
                                        (text.rightKeyFormat, ["%@"]),
                                        (text.importLayerKeyTakenFormat, ["%1$@", "%2$@"])] {
                suite.expect(specifiers.allSatisfy(field.contains), "\(language): \(field) keeps its placeholders")
            }
            suite.expect(text.keyName(KeyLayerKeys.capsLock, capsLock: "CL") == "CL"
                             && text.keyName(key(kVK_RightOption), capsLock: "").contains(text.keyOption)
                             && text.keyName(key(kVK_ANSI_J), capsLock: "", typed: { _ in "Ж" }) == "Ж",
                         "\(language): key names come from the language")
            let layers = KeyLayerConfiguration.makeDefault(name: text.defaultLayerName, keyboardKeys: ansiKeys)
                .appending(KeyLayer(name: "", trigger: nil)).layers
            suite.expect(text.name(of: layers[0], in: layers) == text.defaultLayerName
                             && text.name(of: layers[1], in: layers) == String(format: text.newLayerNameFormat, 2),
                         "\(language): a named layer shows its name; a cleared one its number")
        }
        suite.expect(KeyLayerKeys.legendTable { $0 == key(kVK_ANSI_J) ? "ж" : ($0 == key(kVK_ANSI_K) ? " " : nil) }
                         == [key(kVK_ANSI_J): "Ж"],
                     "legends are capitalized and blank answers dropped")
        suite.expect(KeyLayerKeys.legend(for: .key(keyCode: key(kVK_LeftArrow), modifiers: [.command, .option], exact: false))
                         == "⌥⌘←" && KeyLayerKeys.legend(for: .blocked).isEmpty,
                     "output legends list modifiers in macOS order")
    }
}
