// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What to do with the built-in panel's brightness across a lid or lock
/// transition. Decided from plain values so it can be tested without a
/// display. A closed or sleeping panel reports 0, and the lock screen dims
/// the panel while it is still on. Neither reading is a level to put back.
enum LidBrightnessRestore {
    static let matchTolerance = 0.02
    /// How long to wait after a write before reading the panel again. The
    /// write itself is not delayed. The early gaps are about a frame, so a
    /// panel that is not ready at the lid event is corrected as soon as it
    /// answers. A half-second gap would leave the old level up for that long.
    static let retryWaits: [TimeInterval] = [
        0.015, 0.015, 0.015, 0.015, 0.030, 0.030, 0.060, 0.120, 0.250, 0.500,
    ]

    struct Decision: Equatable {
        var saved: Double?
        /// The level to write now. Nil when this look should only remember.
        var restore: Double?
    }

    enum FollowUp: Equatable {
        case write(thenWait: TimeInterval)
        /// The level matches, but the system can still replace it. Look again
        /// after this pause without writing.
        case wait(TimeInterval)
        case done
        case unfinished
    }

    /// How long to hold the restored level after the lid opens. The display
    /// service waits three seconds after wake before it reads the panel, and
    /// that read can come back lower than the level just written.
    static let defendFor: TimeInterval = 5
    /// How often to look again while a matching level is being held.
    static let defendPoll: TimeInterval = 0.12

    /// On only while Displays is installed, its main switch is on, and the
    /// lid-restore switch under More options is on.
    static func enabled(brightnessAvailable: Bool, controlEnabled: Bool, restoreEnabled: Bool) -> Bool {
        brightnessAvailable && controlEnabled && restoreEnabled
    }

    /// A usable panel level, including off. Nil when the reading is missing
    /// or outside 0...1.
    static func level(_ reading: Double?) -> Double? {
        guard let reading, reading.isFinite, (0...1).contains(reading) else { return nil }
        return reading
    }

    /// The level worth keeping. Zero is what the panel reports once the lid
    /// has shut it down, so it never replaces a level captured while open.
    static func remembered(_ reading: Double?) -> Double? {
        guard let level = level(reading), level > 0 else { return nil }
        return level
    }

    static func decide(lidClosed: Bool, wasClosed: Bool?, saved: Double?,
                       reading: Double?, screenLocked: Bool = false,
                       wasLocked: Bool? = nil) -> Decision {
        let seen = remembered(reading)
        let suspended = lidClosed || screenLocked
        if suspended {
            // A live reading as the lid closes can be the user's last change.
            // A live reading as the screen locks is the system dimming the
            // panel, so it must not replace the level captured while unlocked.
            if lidClosed, !screenLocked {
                return Decision(saved: seen ?? saved, restore: nil)
            }
            return Decision(saved: saved ?? seen, restore: nil)
        }
        let woke = wasClosed == true || wasLocked == true
        if woke {
            // The wake reading can already be 0, or a fade toward some other
            // level. Neither one may replace a level captured before the
            // blank. With nothing saved, the wake reading is the first level.
            guard let saved else { return Decision(saved: seen, restore: nil) }
            return Decision(saved: saved, restore: saved)
        }
        return Decision(saved: seen ?? saved, restore: nil)
    }

    /// The brightness key handler is compiled into the tests without the
    /// watcher. A key the system still applies passes the level it is about
    /// to set, or nil when only the system knows that level. The watcher, when
    /// one is running, drops its queued restore.
    static var controlHandler: ((Double?) -> Void)?

    /// A brightness control the person moved while a restore is queued.
    /// The control wins: the queue is dropped. Zero is the panel being off,
    /// so it does not replace the saved level.
    struct UserChoice: Equatable {
        var cancelRestore: Bool
        var saved: Double?
    }

    static func userChoice(saved: Double?, level: Double) -> UserChoice {
        guard self.level(level) != nil else { return UserChoice(cancelRestore: false, saved: saved) }
        return UserChoice(cancelRestore: true, saved: remembered(level) ?? saved)
    }

    /// How many different levels the panel has shown since the restored one
    /// landed. The first is the system's own wake change and is written
    /// back. The next different one is a person holding another level.
    struct Resistance: Equatable {
        var postMatchDepartures = 0
        var lastMismatch: Double?
    }

    /// A second distinct level, after the restored one has matched, belongs
    /// to the person. One is not enough: the wake replaces the level once.
    static let userResistance = 2

    enum ResistanceResult: Equatable {
        /// Keep the restored level.
        case write
        /// A new level showed up. Look again before writing, so a level that
        /// is still moving is not pushed back.
        case wait
        /// Stop, and keep the level the panel is at now.
        case adopt
    }

    /// Before the restored level has matched, a different reading means the
    /// write has not landed yet. After it has, a new reading is counted and
    /// watched for one look. The same reading again has settled, which is
    /// what the wake does, so it is corrected. A different reading on that
    /// next look is a person moving the level. A match does not clear the
    /// count: each press would otherwise start over and lose to the wake.
    static func resistance(target: Double, readback: Double?, matchedOnce: Bool,
                           state: Resistance) -> (ResistanceResult, Resistance) {
        guard matchedOnce, let reading = remembered(readback) else { return (.write, state) }
        var updated = state
        if abs(reading - target) <= matchTolerance {
            updated.lastMismatch = nil
            return (.write, updated)
        }
        if let last = updated.lastMismatch, abs(last - reading) <= matchTolerance {
            return (.write, updated)
        }
        updated.lastMismatch = reading
        updated.postMatchDepartures += 1
        if updated.postMatchDepartures >= userResistance { return (.adopt, updated) }
        return (.wait, updated)
    }

    /// A control held down while the panel is already off the restored level.
    /// Control Center and another app's keys never enter this process, so the
    /// button and the key are the signal. Zero is a panel that is still
    /// waking, not a level someone set.
    static func yieldsToInput(target: Double, readback: Double?,
                              mouseDown: Bool, brightnessKeyDown: Bool) -> Bool {
        guard mouseDown || brightnessKeyDown,
              let reading = remembered(readback),
              abs(reading - target) > matchTolerance else { return false }
        return true
    }

    /// The first look always writes. A matching read is not proof the system
    /// is finished with the panel: it reports the end of its wake fade
    /// immediately, and it can replace the level a few seconds later. Keep
    /// checking through `defendFor` and write again when the level moves.
    static func followUp(target: Double, readback: Double?, writesIssued: Int,
                         elapsed: TimeInterval) -> FollowUp {
        let matched = level(readback).map { abs($0 - target) <= matchTolerance } ?? false
        if writesIssued == 0 || !matched {
            if writesIssued > 0, elapsed >= defendFor { return .unfinished }
            let wait = writesIssued < retryWaits.count ? retryWaits[writesIssued] : defendPoll
            return .write(thenWait: wait)
        }
        if elapsed >= defendFor { return .done }
        return .wait(defendPoll)
    }
}
