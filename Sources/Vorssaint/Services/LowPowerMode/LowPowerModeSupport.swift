// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The decisions behind Low Power Mode, kept free of IOKit and AppKit so the
/// test harness can pin them down.
enum LowPowerModeSupport {
    /// What powers the Mac right now, as IOKit names it.
    enum PowerSource: Equatable {
        case adapter
        case battery
        /// A UPS, or no answer at all. Never treated as a switch.
        case other
    }

    /// Which power change switches Low Power Mode back on. The raw value is
    /// stored in defaults, so cases can be added but never renamed.
    enum Trigger: String, CaseIterable {
        /// The charger is unplugged: the Mac moves to the battery.
        case unplug
        /// The charger is plugged in: the Mac moves to the adapter.
        case plugIn
        case both

        /// Unknown or missing values fall back to both directions, the
        /// behavior before the choice existed.
        static func sanitized(_ raw: String?) -> Trigger {
            raw.flatMap(Trigger.init(rawValue:)) ?? .both
        }

        func includes(moveTo current: PowerSource) -> Bool {
            switch (self, current) {
            case (.both, .adapter), (.both, .battery), (.unplug, .battery), (.plugIn, .adapter): return true
            default: return false
            }
        }
    }

    /// Maps `IOPSGetProvidingPowerSourceType` (kIOPMACPowerKey,
    /// kIOPMBatteryPowerKey) to a source. Anything else is `.other`.
    static func powerSource(providingType: String?) -> PowerSource {
        switch providingType {
        case "AC Power": return .adapter
        case "Battery Power": return .battery
        default: return .other
        }
    }

    /// Power-source notifications also arrive for every change in charge,
    /// so only a real move between the adapter and the battery counts. A move
    /// in the direction the user chose switches Low Power Mode on; with one
    /// direction chosen, the opposite move switches it off again. nil leaves
    /// it alone, and so does a switch to the state it is already in: running
    /// sudo for nothing.
    static func targetState(previous: PowerSource?,
                            current: PowerSource,
                            lowPowerModeOn: Bool,
                            trigger: Trigger) -> Bool? {
        guard let previous, previous != current, previous != .other, current != .other else { return nil }
        let target = trigger.includes(moveTo: current)
        return target == lowPowerModeOn ? nil : target
    }
}
