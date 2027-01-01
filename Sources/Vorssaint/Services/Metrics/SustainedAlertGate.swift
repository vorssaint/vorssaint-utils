// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Decides when a reading over its limit deserves a notification.
///
/// A single sample proves nothing: a short burst can push the hottest core
/// sensor or the CPU load past the limit and be gone again before the panel
/// is even open. The alert waits for the reading to hold across separate
/// samples. The hold is configurable per instance, and one gate instance
/// serves one reading stream.
struct SustainedAlertGate {
    /// How long the reading has to hold by default.
    static let sustainedSeconds: TimeInterval = 12

    /// How long this gate waits before alerting.
    let requiredHoldSeconds: TimeInterval

    private var heldSince: TimeInterval?
    private var lastReadingAt: TimeInterval?

    init(sustainedSeconds: TimeInterval = SustainedAlertGate.sustainedSeconds) {
        requiredHoldSeconds = sustainedSeconds
    }

    /// Whether the gate is not currently holding a reading.
    var isIdle: Bool { heldSince == nil }

    /// `readAt` is when the metric was actually read. The monitor keeps
    /// serving the last reading in between reads, and counting those repeats
    /// would let one burst age into an alert on its own. It comes from the
    /// system uptime clock, which stops while the Mac sleeps, so a sleep in
    /// the middle cannot pass for a long sustained stretch either.
    mutating func shouldAlert(reading: Double?,
                              threshold: Double,
                              readAt: TimeInterval?) -> Bool {
        guard let reading, let readAt, reading >= threshold else {
            reset()
            return false
        }
        guard readAt != lastReadingAt else { return false }
        lastReadingAt = readAt
        guard let since = heldSince else {
            heldSince = readAt
            return false
        }
        return readAt - since >= requiredHoldSeconds
    }

    mutating func reset() {
        heldSince = nil
        lastReadingAt = nil
    }
}
