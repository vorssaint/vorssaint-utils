// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the Keyboard Layers page shows about the running feature.
enum KeyLayersStatus: Equatable {
    case off
    case running
    case needsAccessibility
    /// An app on the feature's exception list is in front, or open.
    case pausedForApplication(KeyLayerAppPause.Reason)
    case waitingForKeyboard
    /// Another mapping (the Super Key, or one made elsewhere) already owns these
    /// layer keys, by key code.
    case conflict(Set<UInt16>)
    case inconsistentKeyboards
    case systemRefused

    /// The mapping is in place, or refused for a reason a retry won't change.
    var isSettled: Bool {
        switch self {
        case .running, .conflict: return true
        default: return false
        }
    }
}

/// The pure decisions behind one sync of the service: which configuration
/// runs, which layer keys to request, and how a write result reads.
struct KeyLayerSyncPlan: Equatable {
    /// The stored configuration with the Super Key's key taken off any layer.
    let configuration: KeyLayerConfiguration
    let superKeyConflicts: Set<UInt16>
    /// Every layer key applies to all keyboards: the Super Key refuses to run
    /// over keyboards whose tables differ.
    let widenScopes: Bool
    let requests: [KeyLayerHIDRequest]

    /// - Parameters:
    ///   - superKeyOn: the Super Key's switch.
    ///   - superKeyMappingMayExist: its mapping may still be in the table,
    ///     switch on or not. Narrowing before it is gone would strand its key.
    static func make(stored: KeyLayerConfiguration, superKeyOn: Bool, superKeyCode: UInt16,
                     superKeyMappingMayExist: Bool) -> KeyLayerSyncPlan {
        var configuration = stored
        var conflicts: Set<UInt16> = []
        // The Super Key's own key is never a layer key while it is on: it owns
        // that key in the mapping table.
        if superKeyOn {
            for index in configuration.layers.indices where configuration.layers[index].trigger?.keyCode == superKeyCode {
                conflicts.insert(superKeyCode)
                configuration.layers[index].trigger = nil
            }
        }
        let widen = superKeyOn || superKeyMappingMayExist
        return KeyLayerSyncPlan(configuration: configuration, superKeyConflicts: conflicts, widenScopes: widen,
                                requests: KeyLayerHIDMappingSupport.requests(for: configuration, widenScopes: widen))
    }

    /// The status a settled mapping shows.
    var settledStatus: KeyLayersStatus {
        superKeyConflicts.isEmpty ? .running : .conflict(superKeyConflicts)
    }

    /// What a write result means for the tap and the page.
    struct Outcome: Equatable {
        let status: KeyLayersStatus
        /// Whether the tap treats layer keys as layer keys.
        let capturing: Bool
        /// Key code a layer key arrives as → its layer.
        let triggerLayers: [UInt16: UUID]
        /// No keyboard yet: try again shortly.
        let retry: Bool
    }

    /// - Parameter leftover: layer keys still in the table after a failed
    ///   write whose clear also failed. They keep working as layer keys
    ///   rather than becoming dead keys.
    func outcome(of result: KeyLayerMappingResult, leftover: [UInt16: UUID]) -> Outcome {
        if case .applied(let keyCodes) = result {
            return Outcome(status: settledStatus, capturing: true,
                           triggerLayers: Dictionary(uniqueKeysWithValues: keyCodes.map { ($0.value, $0.key) }),
                           retry: false)
        }
        let status: KeyLayersStatus
        switch result {
        case .applied, .systemRefused: status = .systemRefused
        case .noKeyboard: status = .waitingForKeyboard
        case .conflict(let usages):
            let keyCodes = usages.compactMap { KeyLayerKeys.keyCodeForHIDUsage[UInt8(truncatingIfNeeded: $0 & 0xFF)] }
            status = .conflict(Set(keyCodes).union(superKeyConflicts))
        case .inconsistent: status = .inconsistentKeyboards
        }
        return Outcome(status: status, capturing: !leftover.isEmpty, triggerLayers: leftover,
                       retry: result == .noKeyboard)
    }
}
