// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Vorssaint's own Command-Q, held before it quits.
enum OwnQuitHoldTests {
    static func run(_ suite: TestSuite) {
        let duration = OwnQuitHold.duration

        // A quick press shows the reminder and never quits.
        var tap = OwnQuitHold()
        let tapStart = tap.keyDown(isCommandQ: true, isRepeat: false, confirmedElsewhere: false,
                                   recorderListening: false, at: 10)
        let tapEarly = tap.tick(stillHeld: true, ownsKeyboard: true, at: 10 + duration / 4)
        let tapRelease = tap.tick(stillHeld: false, ownsKeyboard: true, at: 10 + duration / 2)
        let tapAfter = tap.tick(stillHeld: false, ownsKeyboard: true, at: 10 + duration * 2)
        suite.expect(tapStart == .begin && tapEarly == .wait && tapRelease == .cancel
                && tapAfter == .wait && !tap.isHolding,
               "a quick Command-Q shows the reminder and is cancelled on release, not quit later")

        // Holding through the deadline quits once; the key repeats meanwhile
        // never restart the hold or reach the Quit menu item.
        var held = OwnQuitHold()
        _ = held.keyDown(isCommandQ: true, isRepeat: false, confirmedElsewhere: false,
                         recorderListening: false, at: 0)
        let repeatWhileHeld = held.keyDown(isCommandQ: true, isRepeat: true, confirmedElsewhere: false,
                                           recorderListening: false, at: 0.4)
        let beforeDeadline = held.tick(stillHeld: true, ownsKeyboard: true, at: duration - 0.01)
        let atDeadline = held.tick(stillHeld: true, ownsKeyboard: true, at: duration)
        let afterQuit = held.tick(stillHeld: true, ownsKeyboard: true, at: duration + 0.1)
        suite.expect(repeatWhileHeld == .swallow && beforeDeadline == .wait
                && atDeadline == .quit && afterQuit == .wait,
               "holding Command-Q through the deadline quits exactly once and swallows the repeats")

        // A second hold after a cancelled one starts its own clock.
        var again = OwnQuitHold()
        _ = again.keyDown(isCommandQ: true, isRepeat: false, confirmedElsewhere: false,
                          recorderListening: false, at: 0)
        _ = again.tick(stillHeld: false, ownsKeyboard: true, at: duration * 0.9)
        let restart = again.keyDown(isCommandQ: true, isRepeat: false, confirmedElsewhere: false,
                                    recorderListening: false, at: duration)
        let notYet = again.tick(stillHeld: true, ownsKeyboard: true, at: duration * 1.5)
        suite.expect(restart == .begin && notYet == .wait,
               "a new press after an early release needs its own full hold")

        // Everything that is not a fresh, unconfirmed Command-Q passes.
        var other = OwnQuitHold()
        let typing = other.keyDown(isCommandQ: false, isRepeat: false, confirmedElsewhere: false,
                                   recorderListening: false, at: 0)
        let replayed = other.keyDown(isCommandQ: true, isRepeat: false, confirmedElsewhere: true,
                                     recorderListening: false, at: 0)
        suite.expect(typing == .pass && replayed == .pass && !other.isHolding,
               "other keys and a press Quit Protection already had held pass through untouched")

        // A repeat with no hold running (the press began before the setting
        // was turned on) is swallowed rather than quitting.
        var stray = OwnQuitHold()
        let strayRepeat = stray.keyDown(isCommandQ: true, isRepeat: true, confirmedElsewhere: false,
                                        recorderListening: false, at: 0)
        suite.expect(strayRepeat == .swallow && !stray.isHolding,
               "a Command-Q repeat outside a hold never reaches the Quit menu item")

        // Focus moving to another app mid-hold leaves the keys down, but the
        // press is no longer at Vorssaint: the hold ends without quitting,
        // even when the deadline passes in the same tick.
        var switched = OwnQuitHold()
        _ = switched.keyDown(isCommandQ: true, isRepeat: false, confirmedElsewhere: false,
                             recorderListening: false, at: 0)
        let focusLost = switched.tick(stillHeld: true, ownsKeyboard: false, at: duration / 2)
        let afterFocusLost = switched.tick(stillHeld: true, ownsKeyboard: true, at: duration * 2)
        suite.expect(focusLost == .abandon && afterFocusLost == .wait && !switched.isHolding,
               "a hold whose focus moves to another app before the deadline never quits")

        var lateSwitch = OwnQuitHold()
        _ = lateSwitch.keyDown(isCommandQ: true, isRepeat: false, confirmedElsewhere: false,
                               recorderListening: false, at: 0)
        let lateFocusLost = lateSwitch.tick(stillHeld: true, ownsKeyboard: false, at: duration)
        suite.expect(lateFocusLost == .abandon,
               "losing focus as the deadline arrives abandons the hold rather than quitting")

        // A shortcut field that is listening gets Command-Q as the binding
        // being typed, repeats included, and no hold starts.
        var recording = OwnQuitHold()
        let recordedPress = recording.keyDown(isCommandQ: true, isRepeat: false, confirmedElsewhere: false,
                                              recorderListening: true, at: 0)
        let recordedRepeat = recording.keyDown(isCommandQ: true, isRepeat: true, confirmedElsewhere: false,
                                               recorderListening: true, at: 0.4)
        suite.expect(recordedPress == .pass && recordedRepeat == .pass && !recording.isHolding,
               "Command-Q goes to a listening shortcut field instead of starting the hold")

        suite.expect(duration == QuitProtectionSupport.defaultHoldDurationMilliseconds / 1_000,
               "Vorssaint's own hold matches Quit Protection's default for other apps")
    }
}
