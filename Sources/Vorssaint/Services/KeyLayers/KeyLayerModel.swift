// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// MARK: - Layer model

/// Which keyboards a layer key listens on. A tap cannot tell keyboards apart,
/// but the keyboard mapping table can, so the scope lives with the layer key:
/// only the scoped keyboard's key becomes the layer key. A keyboard whose own
/// firmware already has layers is then never layered twice.
enum LayerDeviceScope: String {
    case builtIn, all, external
}

/// How a layer key turns its layer on.
enum LayerMode: String {
    /// On while the layer key is down (QMK `MO`).
    case hold
    /// As `hold`; a double tap locks it until the key is tapped again (`TT`).
    case holdDoubleTapToLock
    /// Each tap turns it on or off (`TG`).
    case toggle
}

/// What a key on a layer sends. A key with no mapping is "normal": it falls
/// through to the layer below and finally types its own key (QMK `KC_TRNS`).
enum LayerOutput: Equatable {
    /// A key, optionally with modifiers. `exact` drops the modifiers that are
    /// physically held; otherwise they merge into the output.
    case key(keyCode: UInt16, modifiers: GlobalShortcutModifiers, exact: Bool)
    /// "Blank": the key does nothing while the layer is on (QMK `KC_NO`).
    case blocked
}

struct LayerTrigger: Equatable {
    var keyCode: UInt16
    var scope: LayerDeviceScope
}

struct LayerMapping: Equatable {
    var physicalKeyCode: UInt16
    var output: LayerOutput
}

struct KeyLayer: Equatable, Identifiable {
    var id: UUID
    var name: String
    var colorIndex: Int
    /// Nil when no key is chosen yet, or when loading dropped a key another
    /// layer already holds. A layer without one never turns on.
    var trigger: LayerTrigger?
    var mode: LayerMode
    /// What a quick tap of the layer key sends. Nil does nothing.
    var tapAction: LayerOutput?
    /// Added to every key this layer doesn't assign (normal and blank keys),
    /// so the layer key doubles as a Super key. Empty by default.
    var unsetKeyModifiers: GlobalShortcutModifiers
    var mappings: [LayerMapping]

    init(id: UUID = UUID(), name: String, colorIndex: Int = 0, trigger: LayerTrigger?,
         mode: LayerMode = .hold, tapAction: LayerOutput? = nil,
         unsetKeyModifiers: GlobalShortcutModifiers = [], mappings: [LayerMapping] = []) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
        self.trigger = trigger
        self.mode = mode
        self.tapAction = tapAction
        self.unsetKeyModifiers = unsetKeyModifiers
        self.mappings = mappings
    }

    /// What the key does on this layer; nil means it is normal.
    func mapping(for keyCode: UInt16) -> LayerMapping? {
        mappings.first { $0.physicalKeyCode == keyCode }
    }

    /// Sets (or with nil removes) the mapping of one key.
    mutating func setOutput(_ output: LayerOutput?, for keyCode: UInt16) {
        mappings.removeAll { $0.physicalKeyCode == keyCode }
        if let output { mappings.append(LayerMapping(physicalKeyCode: keyCode, output: output)) }
    }

    // MARK: Layer actions

    /// Every normal key becomes blank, as Keychron's firmware layers usually
    /// ship. Modifiers stay normal so held modifiers still merge, and the layer
    /// key itself is never touched.
    func blankingUnsetKeys(allKeyCodes: [UInt16]) -> KeyLayer {
        var layer = self
        for keyCode in allKeyCodes
        where KeyLayerKeys.canBeMapped(keyCode)
            && keyCode != trigger?.keyCode
            && mapping(for: keyCode) == nil {
            layer.mappings.append(LayerMapping(physicalKeyCode: keyCode, output: .blocked))
        }
        return layer
    }

    /// Every blank key becomes normal again; assigned keys stay.
    func restoringNormalKeys() -> KeyLayer {
        var layer = self
        layer.mappings.removeAll { $0.output == .blocked }
        return layer
    }

    /// Every key back to normal. The layer keeps its name, key and mode.
    func cleared() -> KeyLayer {
        var layer = self
        layer.mappings = []
        return layer
    }
}

struct KeyLayerConfiguration: Equatable {
    static let tapTermRange = 120...400
    static let defaultTapTermMilliseconds = 200

    /// Order is priority: a later layer wins over an earlier one.
    var layers: [KeyLayer]
    var tapTermMilliseconds: Int

    init(layers: [KeyLayer], tapTermMilliseconds: Int = defaultTapTermMilliseconds) {
        self.layers = layers
        self.tapTermMilliseconds = tapTermMilliseconds
    }

    /// One navigation layer on the built-in keyboard's Caps Lock, held to use,
    /// with no tap action, so the feature does something the moment it is
    /// turned on. Every other key on the drawn keyboard (`keyboardKeys`) is
    /// blank, so stray presses on the layer do nothing, as on a firmware
    /// navigation layer. `name` is the localized "Navigation"; once stored it
    /// is the layer's own name, like any other.
    static let defaultLayerID = UUID(uuidString: "6C415952-0000-4000-8000-000000000001")!

    static func makeDefault(name: String, keyboardKeys: [UInt16]) -> KeyLayerConfiguration {
        KeyLayerConfiguration(layers: [
            KeyLayer(id: defaultLayerID, name: name, colorIndex: 0,
                     trigger: LayerTrigger(keyCode: KeyLayerKeys.capsLock, scope: .builtIn),
                     mappings: KeyLayerPreset.navigationIJKL.layerMappings)
                .blankingUnsetKeys(allKeyCodes: keyboardKeys),
        ])
    }

    /// Makes any decoded configuration safe to run: the tap term is clamped,
    /// a layer key used twice on the same keyboards keeps only its first
    /// layer, and nothing may send or be a key the feature does not support.
    static func sanitized(_ configuration: KeyLayerConfiguration) -> KeyLayerConfiguration {
        var result = configuration
        result.tapTermMilliseconds = min(tapTermRange.upperBound,
                                         max(tapTermRange.lowerBound, configuration.tapTermMilliseconds))
        // Layer keys first: only those that survive may block mappings.
        var seenTriggers: [LayerTrigger] = []
        result.layers = configuration.layers.map { layer in
            var layer = layer
            if let trigger = layer.trigger {
                let overlaps = seenTriggers.contains {
                    $0.keyCode == trigger.keyCode && KeyLayerKeys.scopesOverlap($0.scope, trigger.scope)
                }
                if overlaps || !KeyLayerKeys.canBeLayerKey(trigger.keyCode) {
                    layer.trigger = nil
                } else {
                    seenTriggers.append(trigger)
                }
            }
            return layer
        }
        // A key that is a layer key anywhere can be neither mapped nor sent,
        // whatever the keyboards: one physical key has one meaning per layer
        // set, and the drawing has nowhere to show a scoped exception.
        let triggerKeys = Set(seenTriggers.map(\.keyCode))
        result.layers = result.layers.map { layer in
            var layer = layer
            layer.mappings = layer.mappings.filter { mapping in
                guard KeyLayerKeys.canBeMapped(mapping.physicalKeyCode),
                      !triggerKeys.contains(mapping.physicalKeyCode) else { return false }
                if case .key(let keyCode, _, _) = mapping.output {
                    return KeyLayerKeys.canBeOutput(keyCode) && !triggerKeys.contains(keyCode)
                }
                return true
            }
            if case .key(let keyCode, _, _)? = layer.tapAction,
               !KeyLayerKeys.canBeOutput(keyCode) {
                layer.tapAction = nil
            }
            return layer
        }
        return result
    }
}

// MARK: - Editing

extension KeyLayer {
    /// The layer with a new layer key, keeping its keyboards. A layer key
    /// means nothing on its own layer, so any mapping on it goes.
    func settingTrigger(_ keyCode: UInt16?) -> KeyLayer {
        var layer = self
        let scope = trigger?.scope ?? .builtIn
        layer.trigger = keyCode.map { LayerTrigger(keyCode: $0, scope: scope) }
        if let keyCode { layer.setOutput(nil, for: keyCode) }
        return layer
    }
}

extension KeyLayerConfiguration {
    /// Layer keys a layer may pick: those no other layer holds on keyboards
    /// that overlap this layer's.
    func triggerChoices(for layerID: UUID, candidates: [UInt16]) -> [UInt16] {
        let scope = layers.first { $0.id == layerID }?.trigger?.scope ?? .builtIn
        let taken = layers.compactMap { layer -> UInt16? in
            guard layer.id != layerID, let trigger = layer.trigger,
                  KeyLayerKeys.scopesOverlap(trigger.scope, scope) else { return nil }
            return trigger.keyCode
        }
        return candidates.filter { !taken.contains($0) }
    }

    /// Scopes a layer's key may take without overlapping another layer on the
    /// same key, which the next load would quietly undo.
    func allowedScopes(for layerID: UUID) -> [LayerDeviceScope] {
        guard let keyCode = layers.first(where: { $0.id == layerID })?.trigger?.keyCode else {
            return [.builtIn, .all, .external]
        }
        let others = layers.compactMap { layer -> LayerDeviceScope? in
            guard layer.id != layerID, let trigger = layer.trigger, trigger.keyCode == keyCode else { return nil }
            return trigger.scope
        }
        return [LayerDeviceScope.builtIn, .all, .external].filter { scope in
            !others.contains { KeyLayerKeys.scopesOverlap($0, scope) }
        }
    }

    /// The Super Key folded into its layers: each layer on its key adds the
    /// Super Key's modifiers to the keys it doesn't assign.
    func combiningSuperKey(keyCode: UInt16, modifiers: GlobalShortcutModifiers) -> KeyLayerConfiguration {
        var result = self
        for index in result.layers.indices where result.layers[index].trigger?.keyCode == keyCode {
            result.layers[index].unsetKeyModifiers = modifiers
        }
        return result
    }

    /// Adds a layer with the next colour, on its own layer key if it has one
    /// (the import sheet lets the user pick) or else on the next free one.
    func appending(_ layer: KeyLayer) -> KeyLayerConfiguration {
        var layer = layer
        layer.colorIndex = layers.count
        layer.trigger = layer.trigger ?? KeyLayerPresets.firstFreeTrigger(in: self)
        var result = self
        result.layers.append(layer)
        return KeyLayerConfiguration.sanitized(result)
    }
}

// MARK: - Storage

/// The JSON written to defaults. Kept apart from the model so the model stays
/// free of coding concerns, and so an unknown value from a newer build drops
/// one mapping instead of failing the whole load.
enum KeyLayerStorage {
    private struct StoredConfiguration: Codable {
        /// Optional so a record without it still decodes; written as 1.
        var version: Int? = 1
        var layers: [Lenient<StoredLayer>]
        var tapTermMilliseconds: Int?
    }

    /// Fields a newer or damaged record may lack are optional, and each layer
    /// and mapping decodes on its own: one bad entry must not reset the whole
    /// configuration, which the next save would then write over the user's.
    private struct StoredLayer: Codable {
        var id: String
        var name: String?
        var colorIndex: Int?
        var trigger: Lenient<StoredTrigger>?
        var mode: String?
        var tapAction: Lenient<StoredOutput>?
        var unsetKeyModifiers: [String]?
        var mappings: [Lenient<StoredMapping>]?
    }

    /// Decodes to nil instead of failing its container.
    private struct Lenient<Value: Codable>: Codable {
        let value: Value?

        init(_ value: Value) { self.value = value }

        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }

        func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
    }

    private struct StoredTrigger: Codable {
        var keyCode: Int
        var scope: String
    }

    private struct StoredMapping: Codable {
        var key: Int
        var output: StoredOutput
    }

    /// `kind` is the discriminator: a kind this build does not know decodes to
    /// nil and its mapping is dropped.
    private struct StoredOutput: Codable {
        var kind: String
        var keyCode: Int?
        var modifiers: [String]?
        var exact: Bool?
    }

    static func encode(_ configuration: KeyLayerConfiguration) -> String {
        let stored = StoredConfiguration(
            layers: configuration.layers.map { Lenient(storedLayer($0)) },
            tapTermMilliseconds: configuration.tapTermMilliseconds
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(stored),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Nil for anything that is not a stored configuration at all.
    static func decode(_ text: String?) -> KeyLayerConfiguration? {
        guard let data = text?.data(using: .utf8),
              let stored = try? JSONDecoder().decode(StoredConfiguration.self, from: data)
        else { return nil }
        let layers = stored.layers.compactMap { $0.value.flatMap(layer(from:)) }
        return KeyLayerConfiguration.sanitized(KeyLayerConfiguration(
            layers: layers,
            tapTermMilliseconds: stored.tapTermMilliseconds ?? KeyLayerConfiguration.defaultTapTermMilliseconds
        ))
    }

    /// - Parameters:
    ///   - defaultName: the default layer's name, used when nothing is stored yet.
    ///   - keyboardKeys: the drawn keyboard's keys, which the default blanks.
    static func load(from defaults: UserDefaults, defaultName: String, keyboardKeys: [UInt16]) -> KeyLayerConfiguration {
        decode(defaults.string(forKey: DefaultsKey.keyLayersConfiguration))
            ?? KeyLayerConfiguration.makeDefault(name: defaultName, keyboardKeys: keyboardKeys)
    }

    static func save(_ configuration: KeyLayerConfiguration, to defaults: UserDefaults) {
        defaults.set(encode(configuration), forKey: DefaultsKey.keyLayersConfiguration)
    }

    private static func storedLayer(_ layer: KeyLayer) -> StoredLayer {
        StoredLayer(
            id: layer.id.uuidString,
            name: layer.name,
            colorIndex: layer.colorIndex,
            trigger: layer.trigger.map { Lenient(StoredTrigger(keyCode: Int($0.keyCode), scope: $0.scope.rawValue)) },
            mode: layer.mode.rawValue,
            tapAction: layer.tapAction.map { Lenient(storedOutput($0)) },
            unsetKeyModifiers: layer.unsetKeyModifiers.storageTokens,
            mappings: layer.mappings.map {
                Lenient(StoredMapping(key: Int($0.physicalKeyCode), output: storedOutput($0.output)))
            }
        )
    }

    private static func storedOutput(_ output: LayerOutput) -> StoredOutput {
        switch output {
        case .key(let keyCode, let modifiers, let exact):
            return StoredOutput(kind: "key", keyCode: Int(keyCode),
                                modifiers: modifiers.storageTokens, exact: exact)
        case .blocked:
            return StoredOutput(kind: "blocked")
        }
    }

    private static func layer(from stored: StoredLayer) -> KeyLayer? {
        guard let id = UUID(uuidString: stored.id) else { return nil }
        return KeyLayer(
            id: id,
            name: stored.name ?? "",
            colorIndex: stored.colorIndex ?? 0,
            trigger: stored.trigger?.value.flatMap { trigger in
                guard let keyCode = keyCode(trigger.keyCode),
                      let scope = LayerDeviceScope(rawValue: trigger.scope) else { return nil }
                return LayerTrigger(keyCode: keyCode, scope: scope)
            },
            mode: stored.mode.flatMap(LayerMode.init(rawValue:)) ?? .hold,
            tapAction: stored.tapAction?.value.flatMap(output(from:)),
            unsetKeyModifiers: modifiers(stored.unsetKeyModifiers ?? []),
            mappings: (stored.mappings ?? []).compactMap { $0.value }.compactMap { mapping in
                guard let keyCode = keyCode(mapping.key),
                      let output = output(from: mapping.output) else { return nil }
                return LayerMapping(physicalKeyCode: keyCode, output: output)
            }
        )
    }

    private static func output(from stored: StoredOutput) -> LayerOutput? {
        switch stored.kind {
        case "key":
            guard let keyCode = stored.keyCode.flatMap(keyCode) else { return nil }
            return .key(keyCode: keyCode, modifiers: modifiers(stored.modifiers ?? []),
                        exact: stored.exact ?? false)
        case "blocked":
            return .blocked
        default:
            return nil
        }
    }

    private static func keyCode(_ value: Int) -> UInt16? {
        (0...0x7F).contains(value) ? UInt16(value) : nil
    }

    private static func modifiers(_ tokens: [String]) -> GlobalShortcutModifiers {
        var modifiers: GlobalShortcutModifiers = []
        for token in tokens {
            switch token {
            case "control": modifiers.insert(.control)
            case "option": modifiers.insert(.option)
            case "shift": modifiers.insert(.shift)
            case "command": modifiers.insert(.command)
            default: break
            }
        }
        return modifiers
    }
}
