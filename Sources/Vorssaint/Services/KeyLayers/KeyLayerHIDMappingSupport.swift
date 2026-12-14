// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

/// One layer key in the keyboard mapping table: the physical key becomes a
/// spare function key that no app ever sees, so the tap can tell a layer key
/// from typing and the key's own meaning (Caps Lock's lock, a modifier's flag)
/// never fires.
struct KeyLayerHIDEntry: Equatable {
    let layerID: UUID
    let source: UInt64
    let destination: UInt64
    let scope: LayerDeviceScope

    var mapping: SuperKeyMapping { SuperKeyMapping(source: source, destination: destination) }
    var owned: KeyLayerOwnedEntry { KeyLayerOwnedEntry(mapping: mapping, layerID: layerID) }
}

/// An entry this feature wrote, remembered across launches so only it is ever
/// taken out again. The layer it belongs to tells two layers on one physical
/// key (built-in and external scopes) apart; older records lack it.
struct KeyLayerOwnedEntry: Equatable {
    let mapping: SuperKeyMapping
    let layerID: UUID?
}

/// What a table write came to.
enum KeyLayerMappingResult: Equatable {
    /// In place; each layer's key arrives as this key code.
    case applied([UUID: UInt16])
    case noKeyboard
    /// Something else already maps these layer keys (usage values).
    case conflict(Set<UInt64>)
    /// Keyboards carry different mappings from elsewhere; copying one table
    /// onto the others would be wrong.
    case inconsistent
    case systemRefused
}

/// A layer key as the configuration asks for it, before a destination is
/// chosen against what the table already holds.
struct KeyLayerHIDRequest: Equatable {
    let layerID: UUID
    let source: UInt64
    let scope: LayerDeviceScope
}

/// The pure half of how Keyboard Layers shares `UserKeyMapping` with the
/// Super Key and with mappings made elsewhere.
///
/// Ownership is by exact pair: only the source → destination entries this
/// feature wrote (persisted, so a crash guard knows them too) are ever taken
/// out. Every write keeps every other entry exactly as it was.
enum KeyLayerHIDMappingSupport {
    /// Spare destinations in the order layers claim them, with the key code
    /// they arrive as. F20 first: Apple's keyboards with a numeric keypad have
    /// physical F13–F19, and those would otherwise read as a layer key. F18 is
    /// the Super Key's and is never used.
    static let destinations: [(usage: UInt64, keyCode: UInt16)] = [
        (0x70000006F, UInt16(kVK_F20)), (0x70000006E, UInt16(kVK_F19)),
        (0x70000006C, UInt16(kVK_F17)), (0x70000006B, UInt16(kVK_F16)),
        (0x70000006A, UInt16(kVK_F15)), (0x700000069, UInt16(kVK_F14)),
        (0x700000068, UInt16(kVK_F13)),
    ]

    static var maximumLayerKeys: Int { destinations.count }

    static func usage(forKeyCode keyCode: UInt16) -> UInt64? {
        KeyLayerKeys.keyCodeForHIDUsage.first { $0.value == keyCode }
            .map { 0x700000000 | UInt64($0.key) }
    }

    static func keyCode(forDestination usage: UInt64) -> UInt16? {
        destinations.first { $0.usage == usage }?.keyCode
    }

    /// The layer keys a configuration asks for, in layer order. While the
    /// Super Key is on every scope widens to all keyboards: it refuses to run
    /// over keyboards whose tables differ.
    static func requests(for configuration: KeyLayerConfiguration, widenScopes: Bool) -> [KeyLayerHIDRequest] {
        configuration.layers.compactMap { layer in
            guard let trigger = layer.trigger, let source = usage(forKeyCode: trigger.keyCode) else { return nil }
            return KeyLayerHIDRequest(layerID: layer.id, source: source, scope: widenScopes ? .all : trigger.scope)
        }
        .prefix(destinations.count)
        .map { $0 }
    }

    /// Gives each request a destination nothing else in the table points at.
    /// Requests beyond the free destinations get none.
    static func assign(_ requests: [KeyLayerHIDRequest],
                       foreign: [SuperKeyMapping]) -> [(request: KeyLayerHIDRequest, entry: KeyLayerHIDEntry)] {
        let taken = Set(foreign.map(\.destination)).union([SuperKeySupport.triggerUsage])
        let free = destinations.filter { !taken.contains($0.usage) }
        return zip(requests, free).map { request, destination in
            (request, KeyLayerHIDEntry(layerID: request.layerID, source: request.source,
                                       destination: destination.usage, scope: request.scope))
        }
    }

    enum ForeignRead: Equatable {
        case noKeyboard
        /// Every keyboard carries the same entries apart from ours.
        case consistent([SuperKeyMapping])
        case inconsistent
        case unreadable
    }

    /// Reads a `hidutil --get UserKeyMapping` report into the entries that are
    /// not ours. Keyboards may differ only by our own scoped entries.
    static func foreignMappings(in report: String, owned: [SuperKeyMapping]) -> ForeignRead {
        let tables = SuperKeySupport.mappingTables(report, property: SuperKeySupport.userMappingProperty)
            .map { $0.filter { !owned.contains($0) } }
        guard let first = tables.first else {
            return SuperKeySupport.reportsNoKeyboard(report) ? .noKeyboard : .unreadable
        }
        guard tables.dropFirst().allSatisfy({ SuperKeySupport.mappingsMatch($0, first) }) else {
            return .inconsistent
        }
        return .consistent(first)
    }

    /// A layer key whose physical key something else already maps.
    static func conflictingSources(_ requests: [KeyLayerHIDRequest],
                                   foreign: [SuperKeyMapping]) -> Set<UInt64> {
        Set(requests.map(\.source)).intersection(foreign.map(\.source))
    }

    /// The table for every keyboard, then the one for the built-in keyboard,
    /// which is written second and so wins there.
    static func tables(foreign: [SuperKeyMapping],
                       entries: [KeyLayerHIDEntry]) -> (all: [SuperKeyMapping], builtIn: [SuperKeyMapping]) {
        let everywhere = entries.filter { $0.scope == .all }.map(\.mapping)
        let external = entries.filter { $0.scope == .external }.map(\.mapping)
        let builtIn = entries.filter { $0.scope == .builtIn }.map(\.mapping)
        return (foreign + everywhere + external, foreign + everywhere + builtIn)
    }

    /// Every keyboard must end up with one of the two tables, and when the two
    /// differ the built-in one must be on some keyboard: a Mac with no built-in
    /// keyboard would otherwise confirm while its built-in-only layer keys do
    /// nothing. The report does not say which keyboard is built in, so this is
    /// as strict as it can be.
    static func reportConfirms(_ report: String,
                               tables: (all: [SuperKeyMapping], builtIn: [SuperKeyMapping])) -> Bool {
        let found = SuperKeySupport.mappingTables(report, property: SuperKeySupport.userMappingProperty)
        let each = !found.isEmpty && found.allSatisfy {
            SuperKeySupport.mappingsMatch($0, tables.all) || SuperKeySupport.mappingsMatch($0, tables.builtIn)
        }
        let builtInSeen = SuperKeySupport.mappingsMatch(tables.all, tables.builtIn)
            || found.contains { SuperKeySupport.mappingsMatch($0, tables.builtIn) }
        return each && builtInSeen
    }

    /// Built-in-only layer keys on a Mac with no built-in keyboard apply to
    /// every keyboard instead: the setting's intent is "my main keyboard".
    static func widenedBuiltIn(_ entries: [KeyLayerHIDEntry]) -> [KeyLayerHIDEntry] {
        entries.map {
            $0.scope == .builtIn
                ? KeyLayerHIDEntry(layerID: $0.layerID, source: $0.source, destination: $0.destination, scope: .all)
                : $0
        }
    }

    /// Which layer each entry still in the table belongs to, by the key code
    /// it arrives as. Used when a clear failed and entries were left behind:
    /// they keep working as layer keys rather than becoming dead keys.
    static func layerKeyCodes(owned: [KeyLayerOwnedEntry],
                              configuration: KeyLayerConfiguration) -> [UInt16: UUID] {
        var result: [UInt16: UUID] = [:]
        for entry in owned {
            guard let keyCode = keyCode(forDestination: entry.mapping.destination) else { continue }
            let layer = configuration.layers.first { $0.id == entry.layerID }
                ?? configuration.layers.first {
                    $0.trigger.flatMap { usage(forKeyCode: $0.keyCode) } == entry.mapping.source
                }
            if let layer { result[keyCode] = layer.id }
        }
        return result
    }

    // MARK: - Persisted ownership

    /// `source:destination:layer` per entry, comma separated.
    static func encodeOwned(_ entries: [KeyLayerOwnedEntry]) -> String {
        entries.map { entry in
            let base = "\(entry.mapping.source):\(entry.mapping.destination)"
            return entry.layerID.map { "\(base):\($0.uuidString)" } ?? base
        }.joined(separator: ",")
    }

    /// Malformed entries are skipped; a layer id is optional.
    static func decodeOwned(_ text: String?) -> [KeyLayerOwnedEntry] {
        (text ?? "").split(separator: ",").compactMap { record in
            let parts = record.split(separator: ":", omittingEmptySubsequences: false)
            guard (2...3).contains(parts.count),
                  let source = UInt64(parts[0]), let destination = UInt64(parts[1]) else { return nil }
            var layerID: UUID?
            if parts.count == 3 {
                guard let id = UUID(uuidString: String(parts[2])) else { return nil }
                layerID = id
            }
            return KeyLayerOwnedEntry(mapping: SuperKeyMapping(source: source, destination: destination),
                                      layerID: layerID)
        }
    }
}
