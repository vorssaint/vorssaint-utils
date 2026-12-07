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
    /// so only a real move between the adapter and the battery counts, and
    /// only when Low Power Mode is off: switching it on again when it is
    /// already on would run sudo for nothing.
    static func shouldReenable(previous: PowerSource?,
                               current: PowerSource,
                               lowPowerModeOn: Bool) -> Bool {
        guard !lowPowerModeOn, let previous, previous != current else { return false }
        return previous != .other && current != .other
    }
}
