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
    static func pausesForKeepAwake(keepAwakeAvailable: Bool, clamshellPreferred: Bool) -> Bool {
        keepAwakeAvailable && clamshellPreferred
    }

    static func shouldReconnect(enabled: Bool, restoresOnWake: Bool) -> Bool {
        enabled && restoresOnWake
    }

    enum Delay: Int, CaseIterable {
        case immediately = 0
        case fiveMinutes = 5
        case fifteenMinutes = 15
        case thirtyMinutes = 30
        case sixtyMinutes = 60
        case custom = -1

        static let defaultCustomMinutes = 15
        static let customMinutesRange = 1...1_440

        static func minutes(for selection: Int, customMinutes: Int) -> Int {
            let delay = Self(rawValue: selection) ?? .immediately
            guard delay == .custom else { return delay.rawValue }
            return customMinutesRange.contains(customMinutes) ? customMinutes : defaultCustomMinutes
        }
    }

    struct LidState {
        enum Change: Equatable {
            case closed
            case opened
        }

        private(set) var isClosed: Bool?

        /// Apply the first reading too, so a launch in clamshell mode can
        /// turn Bluetooth off or restore it when the lid is already open.
        mutating func update(closed: Bool?) -> Change? {
            guard let closed, closed != isClosed else { return nil }
            isClosed = closed
            return closed ? .closed : .opened
        }

        func keepsBluetoothOff(owesLidRestore: Bool) -> Bool {
            isClosed ?? owesLidRestore
        }
    }

    enum ScreenSleepDelay {
        case awake
        case waiting(since: TimeInterval)
        case elapsed

        mutating func begin(at time: TimeInterval) {
            if case .awake = self { self = .waiting(since: time) }
        }

        func remaining(minutes: Int, at time: TimeInterval) -> TimeInterval? {
            guard minutes > 0, case .waiting(let start) = self else { return nil }
            return max(0, TimeInterval(minutes) * 60 - (time - start))
        }

        mutating func takeAction(minutes: Int, at time: TimeInterval) -> Bool {
            guard remaining(minutes: minutes, at: time) == 0 else { return false }
            self = .elapsed
            return true
        }
    }

    /// What to do at the start of sleep or when the lid closes.
    struct SleepPlan: Equatable {
        /// Whether Bluetooth should be switched off now.
        let powersOff: Bool
        /// Whether to restore Bluetooth at the end of the rule.
        let owesRestore: Bool
    }

    static func sleepPlan(isPoweredOn: Bool, restoresOnWake: Bool) -> SleepPlan {
        guard isPoweredOn else { return SleepPlan(powersOff: false, owesRestore: false) }
        return SleepPlan(powersOff: true, owesRestore: restoresOnWake)
    }

    static func lidClosePlan(isPoweredOn: Bool, owesSleepRestore: Bool) -> SleepPlan {
        SleepPlan(powersOff: isPoweredOn, owesRestore: isPoweredOn || owesSleepRestore)
    }
}

/// Controller power writes return no result. After a restore, check the
/// hardware again before treating Bluetooth as available for reconnection.
final class BluetoothPowerRestore {
    private let readPower: () -> Bool?
    private let turnOn: () -> Void
    private let finished: (Bool) -> Void
    private let schedule: (@escaping () -> Void) -> Void
    private var generation = 0
    private var isRunning = false

    init(readPower: @escaping () -> Bool?, turnOn: @escaping () -> Void,
         finished: @escaping (Bool) -> Void, schedule: @escaping (@escaping () -> Void) -> Void) {
        self.readPower = readPower
        self.turnOn = turnOn
        self.finished = finished
        self.schedule = schedule
    }

    func start(ifOwed owed: Bool) {
        guard owed, !isRunning else { return }
        isRunning = true
        verify(remainingRequests: 3)
    }

    func cancel() {
        generation &+= 1
        isRunning = false
    }

    private func verify(remainingRequests: Int) {
        let power = readPower()
        if power == true || remainingRequests == 0 {
            cancel()
            finished(power == true)
            return
        }
        if power == false { turnOn() }
        schedule { [weak self, generation] in
            guard let self, self.generation == generation else { return }
            self.verify(remainingRequests: remainingRequests - 1)
        }
    }
}
