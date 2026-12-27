// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// "Follow my day" for the keyboard light: where the day is divided, what one
/// look at the light decides in each part of it, and how low it goes.
enum KeyboardLightScheduleTests {
    private typealias Schedule = BrightnessSupport.KeyboardLightSchedule
    private typealias State = Schedule.State

    /// Dim at six in the evening, low at eight, back on at seven.
    private static let evening = Schedule.Times(dimFrom: 18 * 60, lowFrom: 20 * 60, onAt: 7 * 60)
    private static let low: Float = 0.3
    private static let unset = Schedule.unset

    /// The keyboard and the schedule as one. A look reads the level, decides
    /// and writes, the way `BrightnessService` does on its timer.
    private struct Keyboard {
        var level: Float
        var state = State()
        var times = evening
        var low = KeyboardLightScheduleTests.low
        /// Every level written since the keyboard was made.
        private(set) var writes: [Float] = []

        @discardableResult
        mutating func look(minute: Int, userSet: Bool = false, userChose: Bool = false, presence: Bool = false)
            -> (state: State, write: Float?) {
            let look = Schedule.step(low: low, factor: Schedule.factor(times, minuteOfDay: minute), state: state,
                                     level: level, userSet: userSet, userChose: userChose, presence: presence)
            state = look.state
            if let write = look.write {
                level = write
                writes.append(write)
            }
            return look
        }

        /// Someone other than the schedule moves the light: the user, Control
        /// Center, or the system switching it off after a quiet minute.
        mutating func moved(to newLevel: Float) { level = newLevel }

        func ceiling(at minute: Int) -> Float {
            Schedule.ceiling(day: state.day >= 0 ? state.day : 0.6, low: low, factor: Schedule.factor(times, minuteOfDay: minute))
        }
    }

    private static func near(_ a: Float, _ b: Float, tolerance: Float = 0.001) -> Bool { abs(a - b) <= tolerance }

    static func run(_ suite: TestSuite) {
        suite.run("keyboard light schedule: the day") {
            let at = { Schedule.factor(evening, minuteOfDay: $0) }
            suite.expect(at(12 * 60) == 1, "midday is full")
            suite.expect(at(18 * 60 - 1) == 1, "the minute before the dim time is full")
            suite.expect(at(18 * 60) == 1, "the dim time starts the easing at full")
            suite.expect(abs(at(19 * 60) - 0.5) < 0.001, "halfway through the easing is half")
            suite.expect(at(20 * 60) == 0, "the low time is as low as it goes")
            suite.expect(at(2 * 60) == 0, "two in the morning is low")
            suite.expect(at(7 * 60 - 1) == 0, "the minute before the on time is low")
            suite.expect(at(7 * 60) == 1, "the on time is full again")

            // An easing that crosses midnight.
            let lateTimes = Schedule.Times(dimFrom: 22 * 60, lowFrom: 60, onAt: 8 * 60)
            let late = { Schedule.factor(lateTimes, minuteOfDay: $0) }
            suite.expect(abs(late(23 * 60 + 30) - 0.5) < 0.001, "an easing over midnight is halfway at its middle")
            suite.expect(abs(late(0) - 1.0 / 3.0) < 0.001, "an easing over midnight keeps counting past twelve")
            suite.expect(late(60) == 0 && late(8 * 60 - 1) == 0 && late(8 * 60) == 1,
               "an easing over midnight is low until its on time")

            // Times that land on each other.
            suite.expect(Schedule.factor(Schedule.Times(dimFrom: 18 * 60, lowFrom: 18 * 60, onAt: 7 * 60),
                                         minuteOfDay: 18 * 60) == 0,
                         "a dim time equal to the low time jumps straight down")
            let tillMidnightTimes = Schedule.Times(dimFrom: 21 * 60, lowFrom: 7 * 60, onAt: 7 * 60)
            let tillMidnight = { Schedule.factor(tillMidnightTimes, minuteOfDay: $0) }
            suite.expect(tillMidnight(23 * 60 + 59) > 0, "a low time equal to the on time eases instead")
            suite.expect(tillMidnight(21 * 60) == 1, "a low time equal to the on time still starts from full")

            // Every schedule stays inside its range for every minute.
            for dim in stride(from: 0, to: 24 * 60, by: 300) {
                for lowAt in stride(from: 0, to: 24 * 60, by: 400) {
                    let times = Schedule.Times(dimFrom: dim, lowFrom: lowAt, onAt: 90)
                    suite.expect((0...1440).allSatisfy { (0...1).contains(Schedule.factor(times, minuteOfDay: $0)) },
                                 "the factor stays between 0 and 1 all day")
                }
            }
            suite.expect(Schedule.Times(dimFrom: -90, lowFrom: 30 * 60 + 15, onAt: 1440)
                == Schedule.Times(dimFrom: 22 * 60 + 30, lowFrom: 6 * 60 + 15, onAt: 0),
                 "times outside one day wrap around it")

            // The ceiling runs from the day level down to the low one.
            suite.expect(near(Schedule.ceiling(day: 0.8, low: low, factor: 1), 0.8)
                && near(Schedule.ceiling(day: 0.8, low: low, factor: 0.5), 0.55)
                && near(Schedule.ceiling(day: 0.8, low: low, factor: 0), low),
                "the ceiling eases from the day level to the low level")
            suite.expect(near(Schedule.ceiling(day: 0.16, low: low, factor: 0), 0.16)
                && near(Schedule.ceiling(day: 0.16, low: low, factor: 0.5), 0.16),
                "a low level above the day level is never lifted to")
            suite.expect(Schedule.ceiling(day: 0.8, low: 5, factor: 0) == 0.8
                && Schedule.ceiling(day: 0.8, low: -1, factor: 0) == 0,
                "a low level outside the keyboard's range is kept inside it")
        }

        suite.run("keyboard light schedule: full hours and the morning") {
            // The schedule leaves the day alone, whoever set the level.
            var keyboard = Keyboard(level: 0.6)
            suite.expect(keyboard.look(minute: 9 * 60).write == nil, "full hours never write")
            keyboard.moved(to: 0.35)
            suite.expect(keyboard.look(minute: 11 * 60).write == nil && keyboard.level == 0.35,
               "a level someone else chose in full hours stands")
            keyboard.moved(to: 0)
            suite.expect(keyboard.look(minute: 12 * 60, presence: true).write == nil,
               "a light someone else switched off is never switched back on")

            // The morning after a night the schedule shaped.
            var morning = Keyboard(level: low)
            morning.state = State(day: 0.6, written: low)
            let released = morning.look(minute: 7 * 60 + 10, presence: true)
            suite.expect(released.write == 0.6, "waking after the on time brings the day level back")
            suite.expect(released.state.written == unset && released.state.day == unset, "and the schedule then lets go")
            suite.expect(morning.look(minute: 8 * 60).write == nil, "so the day level it brought back is left alone")

            // Still off when full hours came: it waits for the light to return.
            var late = Keyboard(level: 0)
            late.state = State(day: 0.6, written: low)
            suite.expect(late.look(minute: 7 * 60 + 10, presence: true).write == nil,
               "a light that is off in the morning is not switched on when the day level was not off")
            late.moved(to: low)
            suite.expect(late.look(minute: 9 * 60).write == 0.6, "and goes to the day level when the system brings it back")

            // Unless the user picks a level of their own first.
            var chosen = Keyboard(level: 0.4)
            chosen.state = State(day: 0.6, written: low)
            let picked = chosen.look(minute: 9 * 60, userSet: true, userChose: true)
            suite.expect(picked.write == nil && chosen.level == 0.4 && picked.state.written == unset,
               "a level the user sets with the slider in the morning is theirs")

            // A low of 0 switched the light off; only then does the schedule own an off.
            var dark = Keyboard(level: 0)
            dark.state = State(day: 0.6, written: 0)
            suite.expect(dark.look(minute: 7 * 60).write == nil, "the clock alone never switches the light on")
            suite.expect(dark.look(minute: 7 * 60 + 10, presence: true).write == 0.6,
               "waking or unlocking after the on time brings the day level back")
            var onePress = Keyboard(level: 0.0625)
            onePress.state = State(day: 0.6, written: 0)
            suite.expect(onePress.look(minute: 10 * 60, userSet: true).write == 0.6,
               "one brightness key after the schedule's off lands on the day level")

            // A light found above the ceiling the schedule held was raised since,
            // with nobody left to say who (a relaunch the day after a crash).
            var raisedSince = Keyboard(level: 0.5)
            raisedSince.state = State(day: 0.6, written: low)
            let since = raisedSince.look(minute: 9 * 60)
            suite.expect(since.write == nil && raisedSince.level == 0.5 && since.state.written == unset,
               "a light above the ceiling held last night is left where it is")

            // Nothing held, nothing to do; and no stale day level is kept.
            var loose = Keyboard(level: 0.6)
            loose.state = State(day: 0.6, written: unset)
            suite.expect(loose.look(minute: 9 * 60).write == nil && loose.state.day == unset,
               "full hours forget a day level they are not holding, so the evening takes the light as it finds it")
        }

        suite.run("keyboard light schedule: the evening") {
            var keyboard = Keyboard(level: 0.8)
            keyboard.look(minute: 19 * 60)
            suite.expect(near(keyboard.level, 0.55) && keyboard.state.day == 0.8 && near(keyboard.state.written, 0.55),
               "the easing starts from the level the light has and takes it to the ceiling")
            keyboard.look(minute: 19 * 60 + 30)
            suite.expect(near(keyboard.level, 0.425), "and follows the ceiling down")
            keyboard.look(minute: 20 * 60)
            suite.expect(near(keyboard.level, low), "reaching the low level at the low time")
            suite.expect(keyboard.writes == keyboard.writes.sorted(by: >), "the evening only ever writes downward")

            // Already below the low level: left exactly where it is.
            var dimmer = Keyboard(level: 0.16)
            suite.expect(dimmer.look(minute: 19 * 60).write == nil && dimmer.look(minute: 21 * 60).write == nil
                && dimmer.level == 0.16, "a light already under the low level is never lifted or lowered")

            // Away for a while: the system switches the light off and back on.
            keyboard.moved(to: 0)
            suite.expect(keyboard.look(minute: 20 * 60 + 5).write == nil, "an off light is left off")
            keyboard.moved(to: low)
            suite.expect(keyboard.look(minute: 20 * 60 + 10).write == nil, "the system restoring the schedule's level changes nothing")
            keyboard.moved(to: 0.8)
            keyboard.look(minute: 20 * 60 + 30)
            suite.expect(keyboard.level == low, "a raise nobody asked for is capped")

            // Waking into the evening.
            var waking = Keyboard(level: 0.7)
            waking.look(minute: 19 * 60, presence: true)
            suite.expect(near(waking.level, 0.5) && waking.state.day == 0.7,
               "waking during the evening eases to the ceiling of the level woken to")

            // Lowering it is free, and does not become the day level.
            var lowered = Keyboard(level: 0.1)
            lowered.state = State(day: 0.6, written: 0.45)
            suite.expect(lowered.look(minute: 19 * 60 + 30, userSet: true).write == nil && lowered.level == 0.1,
               "a level lowered below the ceiling is left alone")
            suite.expect(lowered.look(minute: 21 * 60).write == nil && near(lowered.state.written, low),
               "and stays the schedule's to bring back in the morning")

            // Raising it above the ceiling holds until the light goes off or the morning comes.
            var raised = Keyboard(level: 0.8)
            raised.state = State(day: 0.6, written: 0.45)
            let hold = raised.look(minute: 19 * 60 + 30, userSet: true)
            suite.expect(hold.write == nil && hold.state.hold && hold.state.written == unset, "a raise above the ceiling holds")
            suite.expect(raised.look(minute: 22 * 60).write == nil && raised.level == 0.8,
               "and stands through the night")
            raised.moved(to: 0)
            suite.expect(raised.look(minute: 1 * 60).state.hold == false, "the light going off ends the hold")
            raised.moved(to: 0.8)
            raised.look(minute: 1 * 60 + 5)
            suite.expect(raised.level == low, "so the system bringing the light back finds the low level again")
            var overnight = Keyboard(level: 0.8)
            overnight.state = hold.state
            let morning = overnight.look(minute: 7 * 60 + 5)
            suite.expect(morning.write == nil && morning.state.hold == false && morning.state.written == unset,
               "a raise still held in the morning is left as the user's level")
            var systemRaise = Keyboard(level: 0.8)
            systemRaise.state = State(day: 0.6, written: 0.45)
            systemRaise.look(minute: 19 * 60 + 30)
            suite.expect(near(systemRaise.level, 0.375) && !systemRaise.state.hold, "the same raise without a user is capped")
        }

        suite.run("keyboard light schedule: the night") {
            var keyboard = Keyboard(level: 0.55)
            keyboard.state = State(day: 0.8, written: 0.55)
            keyboard.look(minute: 20 * 60)
            suite.expect(keyboard.level == low && near(keyboard.state.written, low), "night holds the light at the low level")

            // The system moves it.
            keyboard.moved(to: 0.7)
            keyboard.look(minute: 2 * 60, presence: true)
            suite.expect(keyboard.level == low, "waking at night leaves it at the low level")
            keyboard.moved(to: 0.1)
            suite.expect(keyboard.look(minute: 2 * 60 + 30).write == nil && keyboard.level == 0.1,
               "a level the system lowers it to is left alone")
            keyboard.moved(to: 0)
            suite.expect(keyboard.look(minute: 3 * 60, presence: true).write == nil, "an off light is never switched on at night")

            // The user moves it.
            keyboard.moved(to: low)
            keyboard.look(minute: 3 * 60 + 5)
            var held = Keyboard(level: low)
            held.state = keyboard.state
            held.moved(to: 0.7)
            let hold = held.look(minute: 23 * 60, userSet: true)
            suite.expect(hold.write == nil && hold.state.hold, "switching it up yourself at night holds")
            held.moved(to: 0.2)
            suite.expect(held.look(minute: 23 * 60 + 10).write == nil && held.level == 0.2,
               "and the light stays under the user's hand")
            held.moved(to: 0)
            held.look(minute: 1 * 60)
            held.moved(to: 0.7)
            held.look(minute: 1 * 60 + 5)
            suite.expect(held.level == low, "a later raise nobody made is not theirs")
            var switchedOff = Keyboard(level: 0)
            switchedOff.state = State(day: 0.8, written: low)
            suite.expect(switchedOff.look(minute: 2 * 60, userSet: true).write == nil
                && switchedOff.look(minute: 7 * 60 + 30, presence: true).write == nil,
               "a light the user switched off at night is still off in the morning")

            // The evening never saw the light: the level found at night is taken as the day level.
            var unknown = Keyboard(level: 0.45)
            unknown.look(minute: 22 * 60)
            suite.expect(unknown.level == low && unknown.state.day == 0.45, "a schedule switched on at night eases from what it finds")

            // A low level of 0 is an off.
            var off = Keyboard(level: 0.3)
            off.low = 0
            off.state = State(day: 0.6, written: 0.3)
            off.look(minute: 20 * 60)
            suite.expect(off.level == 0 && off.state.written == 0, "a low level of 0 switches the light off")
            var glow = Keyboard(level: 0.01)
            glow.low = 0
            glow.state = State(day: 0.6, written: 0.01)
            glow.look(minute: 22 * 60)
            suite.expect(glow.level == 0, "an easing that stopped just short of dark is finished at night")
            glow.moved(to: 0.6)
            suite.expect(glow.look(minute: 3 * 60).write == 0, "a light the system switches on is switched off again")
            glow.moved(to: 0.6)
            let own = glow.look(minute: 3 * 60 + 5, userSet: true)
            suite.expect(own.write == nil && own.state.hold, "while switching it on yourself is allowed")
            var stale = Keyboard(level: 0.01)
            stale.low = 0
            stale.state = State(day: 0.6, written: 0.01)
            stale.look(minute: 20 * 60, userSet: true)
            suite.expect(stale.level == 0 && !stale.state.hold,
               "the schedule's own last level of the easing is switched off at the low time, not held")
        }

        suite.run("keyboard light schedule: a day in the life") {
            // One look a minute from nine in the morning until the next noon,
            // with the system and the user each moving the light at night.
            var keyboard = Keyboard(level: 0.6)
            var heldMinutes = 0
            for minute in stride(from: 9 * 60, through: 36 * 60, by: 1) {
                let clock = minute % (24 * 60)
                if clock == 23 * 60 { keyboard.moved(to: 0.5) }   // the user raises it
                if clock == 90 { keyboard.moved(to: 0) }          // and leaves; the system switches it off
                if clock == 2 * 60 { keyboard.moved(to: 0.6) }     // the system, in a dark room
                let before = keyboard.level
                let writes = keyboard.writes.count
                let held = keyboard.state.hold
                keyboard.look(minute: clock, userSet: clock == 23 * 60, presence: clock == 7 * 60 + 30)

                if held || clock == 23 * 60 {
                    suite.expect(keyboard.writes.count == writes, "a light the user holds is not written (\\(clock) minutes)")
                    heldMinutes += 1
                } else if clock >= 20 * 60 || clock < 7 * 60 {
                    suite.expect(keyboard.level <= low + Schedule.tolerance, "night stays at or under the low level (\\(clock) minutes)")
                } else if clock >= 18 * 60 {
                    suite.expect(keyboard.level <= keyboard.ceiling(at: clock) + Schedule.tolerance,
                                 "the evening keeps the light under its ceiling (\\(clock) minutes)")
                }
                if clock != 7 * 60 {
                    suite.expect(keyboard.level <= before + Schedule.tolerance || held,
                                 "the schedule never raises the light, except to bring back the day level (\\(clock) minutes)")
                }
                if clock == 12 * 60 {
                    suite.expect(keyboard.level == 0.6 && keyboard.state.written == unset,
                                 "the next noon the light is back at the day level and left alone")
                }
            }
            suite.expect(heldMinutes > 60, "the user's raise stood from eleven until the light went off")
            let evening = keyboard.writes.filter { $0 > low && $0 < 0.6 }
            suite.expect(evening.count >= 8 && evening == evening.sorted(by: >),
                         "an easing is a run of small downward steps, not one jump")
            // The easing from 0.6 to 0.3 writes levels in between; what must hold is that
            // nothing ever goes up except the single morning return to the day level.
            let steps = keyboard.writes
            suite.expect(steps.last == 0.6 && steps.dropLast().count(where: { $0 == 0.6 }) == 0,
                         "the day level is written exactly once, at the end: the morning return")
            suite.expect(steps.dropLast() == steps.dropLast().sorted(by: >),
                         "and every step before it goes down")
        }

        suite.run("keyboard light schedule: settings") {
            let exported = SettingsBackupSupport.exportKeys()
            for key in [DefaultsKey.keyboardLightScheduleEnabled, DefaultsKey.keyboardLightScheduleDimFrom,
                        DefaultsKey.keyboardLightScheduleLowFrom, DefaultsKey.keyboardLightScheduleOnAt,
                        DefaultsKey.keyboardLightScheduleLowLevel] {
                suite.expect(exported.contains(key), "the schedule's settings travel in a backup")
            }
            for key in [DefaultsKey.keyboardLightScheduleDayLevel, DefaultsKey.keyboardLightScheduleLevel] {
                suite.expect(!exported.contains(key), "where the schedule left this Mac's keyboard stays here")
            }
            suite.expect(Defaults.registeredDefaults[DefaultsKey.keyboardLightScheduleEnabled] as? Bool == false
                && Defaults.registeredDefaults[DefaultsKey.keyboardLightScheduleDimFrom] as? Int == 18 * 60
                && Defaults.registeredDefaults[DefaultsKey.keyboardLightScheduleLowFrom] as? Int == 21 * 60
                && Defaults.registeredDefaults[DefaultsKey.keyboardLightScheduleOnAt] as? Int == 7 * 60
                && Defaults.registeredDefaults[DefaultsKey.keyboardLightScheduleLowLevel] as? Double == 0.2,
                "the schedule is off by default, easing from six to a low of 20% by nine and on at seven")
            let now = Date()
            let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
            suite.expect(Schedule.minuteOfDay(of: now) == (parts.hour ?? 0) * 60 + (parts.minute ?? 0),
                         "the minute of the day comes from the clock the Mac shows")
        }
    }
}
