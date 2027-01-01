// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum LidBrightnessRestoreTests {
    static func run(_ suite: TestSuite) {
        suite.expect(LidBrightnessRestore.level(0) == 0
                && LidBrightnessRestore.level(1) == 1
                && LidBrightnessRestore.level(0.4) == 0.4,
               "a panel reading inside 0...1 is a level")
        suite.expect(LidBrightnessRestore.level(nil) == nil
                && LidBrightnessRestore.level(.nan) == nil
                && LidBrightnessRestore.level(-0.01) == nil
                && LidBrightnessRestore.level(1.01) == nil,
               "a missing or out-of-range panel reading is not a level")
        suite.expect(LidBrightnessRestore.remembered(0) == nil
                && LidBrightnessRestore.remembered(nil) == nil
                && LidBrightnessRestore.remembered(0.4) == 0.4,
               "a dark reading is not remembered; a closed panel reports 0")
        suite.expect(LidBrightnessRestore.enabled(
                brightnessAvailable: true, controlEnabled: true, restoreEnabled: true),
               "the lid restore runs when Displays is on and its switch is on")
        suite.expect(!LidBrightnessRestore.enabled(
                brightnessAvailable: true, controlEnabled: true, restoreEnabled: false)
                && !LidBrightnessRestore.enabled(
                    brightnessAvailable: true, controlEnabled: false, restoreEnabled: true)
                && !LidBrightnessRestore.enabled(
                    brightnessAvailable: false, controlEnabled: true, restoreEnabled: true),
               "the lid restore stays off until Displays and its switch are both on")

        let learned = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: nil, saved: nil, reading: 0.55)
        suite.expect(learned == .init(saved: 0.55, restore: nil),
               "the first look with the lid open remembers the panel and does not write")

        let closedAsleep = LidBrightnessRestore.decide(
            lidClosed: true, wasClosed: false, saved: 0.55, reading: 0)
        suite.expect(closedAsleep == .init(saved: 0.55, restore: nil),
               "closing the lid keeps the saved level when the panel already reads off")

        let closedLive = LidBrightnessRestore.decide(
            lidClosed: true, wasClosed: false, saved: 0.55, reading: 0.7)
        suite.expect(closedLive == .init(saved: 0.7, restore: nil),
               "a panel that still has a level as the lid closes replaces the saved one")

        let opened = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: true, saved: 0.55, reading: 0)
        suite.expect(opened == .init(saved: 0.55, restore: 0.55),
               "opening the lid writes the saved level and ignores the wake reading")

        let openedDifferent = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: true, saved: 0.55, reading: 0.9)
        suite.expect(openedDifferent.restore == 0.55 && openedDifferent.saved == 0.55,
               "a different level already showing at wake does not replace the saved one")

        let openedNothing = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: true, saved: nil, reading: 0.4)
        suite.expect(openedNothing == .init(saved: 0.4, restore: nil),
               "opening with nothing saved starts remembering and does not invent a write")

        let stayed = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: false, saved: 0.55, reading: 0.6)
        suite.expect(stayed == .init(saved: 0.6, restore: nil),
               "while the lid stays open the level is updated and not written back")

        let stayedDark = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: false, saved: 0.55, reading: 0)
        suite.expect(stayedDark == .init(saved: 0.55, restore: nil),
               "a zero reading while open does not wipe the saved level")

        let firstClosed = LidBrightnessRestore.decide(
            lidClosed: true, wasClosed: nil, saved: 0.4, reading: 0)
        suite.expect(firstClosed == .init(saved: 0.4, restore: nil),
               "a launch into a closed lid keeps the stored level and waits for the open")

        let locked = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: false, saved: 1, reading: 0.4,
            screenLocked: true, wasLocked: false)
        suite.expect(locked == .init(saved: 1, restore: nil),
               "locking keeps the saved level when the panel has already dimmed")

        let unlocked = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: false, saved: 1, reading: 0.4,
            screenLocked: false, wasLocked: true)
        suite.expect(unlocked == .init(saved: 1, restore: 1),
               "unlocking writes the saved level and ignores the dim reading")

        let unlockWhileClosed = LidBrightnessRestore.decide(
            lidClosed: true, wasClosed: true, saved: 1, reading: 0,
            screenLocked: false, wasLocked: true)
        suite.expect(unlockWhileClosed == .init(saved: 1, restore: nil),
               "unlocking with the lid still closed waits for the lid")

        let openWhileLocked = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: true, saved: 1, reading: 0.4,
            screenLocked: true, wasLocked: true)
        suite.expect(openWhileLocked == .init(saved: 1, restore: nil),
               "opening the lid on the lock screen waits for unlock")

        let chosen = LidBrightnessRestore.userChoice(saved: 1, level: 0.4)
        suite.expect(chosen == .init(cancelRestore: true, saved: 0.4),
               "a brightness control drops the queued restore and keeps the level that was set")
        let chosenOff = LidBrightnessRestore.userChoice(saved: 1, level: 0)
        suite.expect(chosenOff == .init(cancelRestore: true, saved: 1),
               "setting the panel off drops the queue and does not store zero")
        let notALevel = LidBrightnessRestore.userChoice(saved: 1, level: .nan)
        suite.expect(notALevel == .init(cancelRestore: false, saved: 1),
               "a level that is not a brightness leaves the queue alone")

        let launchLocked = LidBrightnessRestore.decide(
            lidClosed: false, wasClosed: nil, saved: 1, reading: 0.4,
            screenLocked: true, wasLocked: nil)
        suite.expect(launchLocked == .init(saved: 1, restore: nil),
               "a launch into the lock screen keeps the stored level and waits for unlock")

        switch LidBrightnessRestore.followUp(target: 0.5, readback: 0.5, writesIssued: 0, elapsed: 0) {
        case .write(let wait):
            suite.expect(wait == LidBrightnessRestore.retryWaits[0],
                   "the first look writes even when the reading already matches, to cut the wake fade")
        default:
            suite.expect(false, "the first look writes even when the reading already matches")
        }
        suite.expect(LidBrightnessRestore.followUp(target: 0.5, readback: 0.51, writesIssued: 1, elapsed: 0)
                == .wait(LidBrightnessRestore.defendPoll),
               "a matching read right after the write keeps watching; the system can still replace the level")
        suite.expect(LidBrightnessRestore.followUp(
            target: 0.5, readback: 0.51, writesIssued: 1, elapsed: LidBrightnessRestore.defendFor) == .done,
               "once the wake window has passed, a reading within tolerance is done")
        suite.expect(LidBrightnessRestore.followUp(target: 0.5, readback: 0.2, writesIssued: 2, elapsed: 3)
                == .write(thenWait: LidBrightnessRestore.retryWaits[2]),
               "a level that drops during the wake window is written again")
        suite.expect(LidBrightnessRestore.followUp(
            target: 0.5, readback: 0.2, writesIssued: LidBrightnessRestore.retryWaits.count, elapsed: 3)
                == .write(thenWait: LidBrightnessRestore.defendPoll),
               "after the short retries, a drift inside the wake window is still corrected")
        suite.expect(LidBrightnessRestore.followUp(target: 0.5, readback: 0, writesIssued: 1, elapsed: 0)
                == .write(thenWait: LidBrightnessRestore.retryWaits[1]),
               "a dark reading after a write tries again")
        suite.expect(LidBrightnessRestore.followUp(target: 0.5, readback: nil, writesIssued: 1, elapsed: 0)
                == .write(thenWait: LidBrightnessRestore.retryWaits[1]),
               "a missing panel after a write tries again")
        suite.expect(LidBrightnessRestore.followUp(
            target: 0.5, readback: 0, writesIssued: LidBrightnessRestore.retryWaits.count,
            elapsed: LidBrightnessRestore.defendFor) == .unfinished,
               "a panel that never reaches the level stops after the wake window")
        suite.expect(LidBrightnessRestore.followUp(
            target: 0.5, readback: 0.5, writesIssued: LidBrightnessRestore.retryWaits.count,
            elapsed: LidBrightnessRestore.defendFor) == .done,
               "a match after the wake window is done")

        let fresh = LidBrightnessRestore.Resistance()
        suite.expect(LidBrightnessRestore.resistance(
            target: 0.7, readback: 0.3, matchedOnce: false, state: fresh) == (.write, fresh),
               "before the restored level has matched, a different reading is the write still landing")

        let firstDrift = LidBrightnessRestore.resistance(
            target: 0.7, readback: 0.5, matchedOnce: true, state: fresh)
        suite.expect(firstDrift == (.wait, .init(postMatchDepartures: 1, lastMismatch: 0.5)),
               "the first new level is watched once, so a level that is still moving is not written over")
        suite.expect(LidBrightnessRestore.resistance(
            target: 0.7, readback: 0.51, matchedOnce: true, state: firstDrift.1)
                == (.write, firstDrift.1),
               "the same level again has settled, so the wake change is corrected")
        suite.expect(LidBrightnessRestore.resistance(
            target: 0.7, readback: 0, matchedOnce: true, state: firstDrift.1) == (.write, firstDrift.1),
               "a dark reading after the restore lands is not a chosen level")
        suite.expect(LidBrightnessRestore.resistance(
            target: 0.7, readback: nil, matchedOnce: true, state: firstDrift.1) == (.write, firstDrift.1),
               "a missing panel after the restore lands is not a chosen level")

        let held = LidBrightnessRestore.resistance(
            target: 0.7, readback: 0.3, matchedOnce: true, state: firstDrift.1)
        suite.expect(held == (.adopt, .init(postMatchDepartures: 2, lastMismatch: 0.3)),
               "a second distinct level is a person holding it, so the restore stops")

        let back = LidBrightnessRestore.resistance(
            target: 0.7, readback: 0.71, matchedOnce: true,
            state: .init(postMatchDepartures: 1, lastMismatch: 0.3))
        suite.expect(back == (.write, .init(postMatchDepartures: 1, lastMismatch: nil)),
               "a reading back on the restored level clears the last miss and keeps the count")
        suite.expect(LidBrightnessRestore.resistance(
            target: 0.7, readback: 0.3, matchedOnce: true, state: back.1).0 == .adopt,
               "the next level after one that was corrected is kept")

        suite.expect(LidBrightnessRestore.yieldsToInput(
            target: 0.7, readback: 0.3, mouseDown: true, brightnessKeyDown: false),
               "a drag that has already moved the panel stops the restore")
        suite.expect(LidBrightnessRestore.yieldsToInput(
            target: 0.7, readback: 0.3, mouseDown: false, brightnessKeyDown: true),
               "a brightness key that is still down stops the restore")
        suite.expect(!LidBrightnessRestore.yieldsToInput(
            target: 0.7, readback: 0.71, mouseDown: true, brightnessKeyDown: true)
                && !LidBrightnessRestore.yieldsToInput(
                    target: 0.7, readback: 0.3, mouseDown: false, brightnessKeyDown: false)
                && !LidBrightnessRestore.yieldsToInput(
                    target: 0.7, readback: 0, mouseDown: true, brightnessKeyDown: true)
                && !LidBrightnessRestore.yieldsToInput(
                    target: 0.7, readback: nil, mouseDown: true, brightnessKeyDown: true),
               "a matching, dark, missing, or unheld level does not stop the restore")
    }
}
