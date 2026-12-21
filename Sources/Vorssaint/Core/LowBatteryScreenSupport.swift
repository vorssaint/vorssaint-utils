// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the low battery screen shows for one battery reading.
enum LowBatteryScreenStage: Equatable {
    case none
    /// The screen dims with a message. One click or Esc dismisses it.
    case warning
    /// A darker screen that stays until the charger is connected. Holding Esc
    /// or the mouse snoozes it until the battery drops another percent.
    case block
}

/// One battery reading, reduced to what the screen decides on.
struct LowBatteryScreenReading: Equatable {
    var percent: Int
    var onBattery: Bool
    /// Minutes until empty, when macOS has an estimate.
    var minutesLeft: Int?
}

/// Decides which stage to show. No UI and no battery access, so a test can
/// walk it through a whole discharge.
struct LowBatteryScreenPolicy {
    static let defaultWarnPercent = 10
    static let defaultBlockPercent = 5
    static let warnRange = 5...30
    static let blockRange = 1...15
    /// How long Esc or the mouse is held to keep working through the block.
    static let holdSeconds = 2.0

    var warnAt = defaultWarnPercent
    var blockAt = defaultBlockPercent

    private(set) var warningDismissed = false
    /// The block stays hidden while the battery is at or above this percent.
    private(set) var snoozedAt: Int?

    /// Levels as stored, made safe: each inside its range, and the warning
    /// never below the block so the block always has a warning before it.
    static func sanitized(warn: Int, block: Int) -> (warn: Int, block: Int) {
        let block = blockRange.contains(block) ? block : defaultBlockPercent
        let warn = warnRange.contains(warn) ? warn : defaultWarnPercent
        return (max(warn, block), block)
    }

    mutating func stage(for reading: LowBatteryScreenReading) -> LowBatteryScreenStage {
        guard reading.onBattery else {
            warningDismissed = false
            snoozedAt = nil
            return .none
        }
        if reading.percent <= blockAt {
            if let snoozedAt, reading.percent >= snoozedAt { return .none }
            return .block
        }
        snoozedAt = nil
        if reading.percent <= warnAt {
            return warningDismissed ? .none : .warning
        }
        warningDismissed = false
        return .none
    }

    mutating func dismiss(_ stage: LowBatteryScreenStage, at percent: Int) {
        switch stage {
        case .warning: warningDismissed = true
        case .block: snoozedAt = percent
        case .none: break
        }
    }
}
