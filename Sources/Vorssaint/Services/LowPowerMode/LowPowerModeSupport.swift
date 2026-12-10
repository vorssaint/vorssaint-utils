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
    /// it alone.
    ///
    /// Switching on is skipped when it is already on: running sudo for
    /// nothing. Switching off is not. `pmset -a lowpowermode 1` turns it on for
    /// both the battery and the adapter, and turning it off in Control Center
    /// clears only the source in use, so macOS itself turns it back on at the
    /// power change, often after this notification has read it as off.
    /// `pmset -a lowpowermode 0` clears both, whatever the state reads.
    static func targetState(previous: PowerSource?,
                            current: PowerSource,
                            lowPowerModeOn: Bool,
                            trigger: Trigger) -> Bool? {
        guard let previous, previous != current, previous != .other, current != .other else { return nil }
        if trigger.includes(moveTo: current) {
            return lowPowerModeOn ? nil : true
        }
        return trigger == .both ? nil : false
    }
}
