// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The decisions behind Bluetooth on sleep, kept free of AppKit and IOKit so
/// they can be tested directly.
///
/// The rule the whole feature turns on: Vorssaint only ever puts back what it
/// took away. Bluetooth already off when the Mac went to sleep is never
/// switched on for the user, which is the part a plain sleep-and-wake toggle
/// gets wrong.
enum BluetoothSleepSupport {
    /// What to do as the Mac goes to sleep.
    struct SleepPlan: Equatable {
        /// Whether Bluetooth should be switched off now.
        let powersOff: Bool
        /// Whether a later wake owes the user a restore.
        let owesRestore: Bool
    }

    static func sleepPlan(isPoweredOn: Bool, restoresOnWake: Bool) -> SleepPlan {
        guard isPoweredOn else { return SleepPlan(powersOff: false, owesRestore: false) }
        return SleepPlan(powersOff: true, owesRestore: restoresOnWake)
    }
}

/// The power setter has no result. Recheck only during a short wake window,
/// keeping the recorded restore alive if another sleep interrupts that window.
final class BluetoothWakeRestore {
    private let read: () -> Int32?
    private let turnOn: () -> Void
    private let clearPending: () -> Void
    private let schedule: (@escaping () -> Void) -> Void
    private var generation = 0
    private(set) var isRunning = false

    init(read: @escaping () -> Int32?, turnOn: @escaping () -> Void,
         clearPending: @escaping () -> Void, schedule: @escaping (@escaping () -> Void) -> Void) {
        self.read = read
        self.turnOn = turnOn
        self.clearPending = clearPending
        self.schedule = schedule
    }

    func start(ifOwed owed: Bool) {
        guard owed, !isRunning else { return }
        isRunning = true
        check(remaining: 3)
    }

    func cancel() {
        generation += 1
        isRunning = false
    }

    private func check(remaining: Int) {
        let power = read()
        guard power != 1, remaining > 0 else {
            // Expire a failed request too, so a later manual off stays off.
            cancel()
            clearPending()
            return
        }
        if power == 0 { turnOn() }
        schedule { [weak self, generation] in
            guard let self, self.generation == generation else { return }
            self.check(remaining: remaining - 1)
        }
    }
}
