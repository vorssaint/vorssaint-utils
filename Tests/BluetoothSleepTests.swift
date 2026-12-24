// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

enum BluetoothSleepTests {
    static func run(_ suite: TestSuite) {
        suite.expect(BluetoothSleepSupport.shouldReconnect(enabled: true, restoresOnWake: true),
                     "automatic reconnection starts when both switches are on")
        suite.expect(!BluetoothSleepSupport.shouldReconnect(enabled: true, restoresOnWake: false),
                     "turning off wake restoration suspends the saved reconnect choice")
        suite.expect(!BluetoothSleepSupport.shouldReconnect(enabled: false, restoresOnWake: true),
                     "wake restoration alone does not enable reconnection")

        typealias Delay = BluetoothSleepSupport.Delay
        suite.expect(Delay.minutes(for: 0, customMinutes: 45) == 0,
                     "zero keeps immediate system sleep")
        suite.expect(Delay.minutes(for: 15, customMinutes: 45) == 15,
                     "a preset ignores the saved custom choice")
        suite.expect(Delay.minutes(for: Delay.custom.rawValue, customMinutes: 23) == 23,
                     "Custom uses the entered minutes")
        suite.expect(Delay.minutes(for: Delay.custom.rawValue, customMinutes: -5) == 15
                  && Delay.minutes(for: Delay.custom.rawValue, customMinutes: Int.max) == 15,
                     "invalid imported custom delays use the default")
        suite.expect(Delay.minutes(for: 2, customMinutes: 23) == 0,
                     "an unknown selection retains the original immediate behavior")

        var screen = BluetoothSleepSupport.ScreenSleepDelay.awake
        suite.expect(screen.remaining(minutes: 15, at: 20) == nil,
                     "no countdown runs before the display goes to sleep")
        screen.begin(at: 20)
        suite.expect(screen.remaining(minutes: 0, at: 20) == nil,
                     "immediate mode ignores display sleep")
        screen.begin(at: 100)
        suite.expect(screen.remaining(minutes: 15, at: 800) == 120,
                     "a duplicate notification does not restart the delay")
        suite.expect(!screen.takeAction(minutes: 15, at: 919)
                  && screen.takeAction(minutes: 15, at: 920),
                     "the shutdown becomes due exactly at the selected delay")
        screen.begin(at: 921)
        suite.expect(!screen.takeAction(minutes: 15, at: 2_000),
                     "the delayed shutdown runs only once per display sleep")
        screen = .awake
        screen.begin(at: 2_000)
        screen = .awake
        suite.expect(!screen.takeAction(minutes: 15, at: 2_900),
                     "waking the screen or entering system sleep cancels the countdown")
        screen.begin(at: 3_000)
        suite.expect(screen.remaining(minutes: 5, at: 3_075) == 225,
                     "a subsequent sleep begins a fresh countdown")

        var lid = BluetoothSleepSupport.LidState()
        suite.expect(lid.keepsBluetoothOff(owesLidRestore: true),
                     "after a restart the app waits for a valid lid reading before restoring")
        suite.expect(lid.update(closed: false) == .opened,
                     "launching with the lid already open can settle a pending lid restore")
        suite.expect(lid.update(closed: true) == .closed,
                     "closing the lid triggers the switch-off")
        suite.expect(lid.update(closed: nil) == nil && lid.keepsBluetoothOff(owesLidRestore: false),
                     "a missing reading or a wake with the lid closed cannot release the lid rule")
        suite.expect(lid.update(closed: true) == nil,
                     "repeated closed readings do not set a new restore")
        suite.expect(lid.update(closed: false) == .opened && !lid.keepsBluetoothOff(owesLidRestore: true),
                     "opening the lid lets Bluetooth be restored")
        suite.expect(lid.update(closed: false) == nil,
                     "leaving the lid open avoids repeated restores")
        var closedAtLaunch = BluetoothSleepSupport.LidState()
        suite.expect(closedAtLaunch.update(closed: true) == .closed,
                     "the lid rule also applies on launch in clamshell mode")

        let closePoweredOn = BluetoothSleepSupport.lidClosePlan(isPoweredOn: true, owesSleepRestore: false)
        suite.expect(closePoweredOn.powersOff && closePoweredOn.owesRestore,
                     "the lid rule turns Bluetooth off on close and restores it on open")
        let closePoweredOff = BluetoothSleepSupport.lidClosePlan(isPoweredOn: false, owesSleepRestore: false)
        suite.expect(!closePoweredOff.powersOff && !closePoweredOff.owesRestore,
                     "Bluetooth manually turned off stays off when reopening the lid")
        let closeAfterScreenSleep = BluetoothSleepSupport.lidClosePlan(isPoweredOn: false, owesSleepRestore: true)
        suite.expect(!closeAfterScreenSleep.powersOff && closeAfterScreenSleep.owesRestore,
                     "a pending sleep restore waits for the lid to open")

        checkPowerRestore(suite)
    }

    private static func checkPowerRestore(_ suite: TestSuite) {
        var power: Bool? = false
        var reads = 0
        var requests = 0
        var confirmations: [Bool] = []
        var checks: [() -> Void] = []
        let restore = BluetoothPowerRestore(readPower: {
            reads += 1
            return power
        }, turnOn: {
            requests += 1
        }, finished: {
            confirmations.append($0)
        }, schedule: {
            checks.append($0)
        })

        func checkAgain() {
            guard !checks.isEmpty else {
                suite.expect(false, "an unconfirmed restore schedules another power check")
                return
            }
            checks.removeFirst()()
        }

        restore.start(ifOwed: false)
        suite.expect(reads == 0 && requests == 0 && checks.isEmpty && confirmations.isEmpty,
                     "Bluetooth already off before sleep gets no reads or writes on wake")

        power = true
        restore.start(ifOwed: true)
        suite.expect(reads == 1 && requests == 0 && checks.isEmpty && confirmations == [true],
                     "Bluetooth already restored needs no power-on request")

        power = false
        restore.start(ifOwed: true)
        restore.start(ifOwed: true)
        suite.expect(requests == 1 && checks.count == 1 && confirmations == [true],
                     "duplicate wake events share one restore and an issued request is not confirmation")
        checkAgain()
        suite.expect(requests == 2 && confirmations == [true],
                     "a dropped request is retried while the controller still reports off")
        power = true
        checkAgain()
        suite.expect(requests == 2 && checks.isEmpty && confirmations == [true, true],
                     "confirmation stops retries and makes the restore available for reconnection")

        power = false
        restore.start(ifOwed: true)
        let interruptedCheck = checks.first
        checks.removeAll()
        restore.cancel()
        restore.start(ifOwed: true)
        let requestsAfterRestart = requests
        interruptedCheck?()
        suite.expect(interruptedCheck != nil && requests == requestsAfterRestart && checks.count == 1,
                     "a callback from before a new sleep cannot affect the next wake")
        for _ in 0..<3 { checkAgain() }
        suite.expect(requests == requestsAfterRestart + 2 && checks.isEmpty && confirmations == [true, true, false],
                     "a failed restore ends after three power-on requests and a final read")

        power = nil
        let requestsBeforeUnknown = requests
        restore.start(ifOwed: true)
        for _ in 0..<3 { checkAgain() }
        suite.expect(requests == requestsBeforeUnknown && checks.isEmpty && confirmations == [true, true, false, false],
                     "an unknown controller state times out without switching Bluetooth on")
    }
}
