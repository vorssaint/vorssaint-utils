// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum MenuBarCatType: String, CaseIterable, Identifiable {
    case shorthair, tabby, tuxedo, siamese, longhair, bobtail

    var id: String { rawValue }

    static let standard = MenuBarCatType.shorthair
}

/// How the person wants the cat to look.
struct MenuBarCatLook: Equatable {
    var type: MenuBarCatType
    /// Nil takes the color the menu bar writes with.
    var color: ColorValue?

    /// The color offered first to someone who turns automatic off: ginger.
    static let defaultColorHex = "#FF9F33"

    /// - Parameter colorHex: The saved color, which counts while the cat has
    ///   its own.
    init(type: MenuBarCatType = .standard, usesOwnColor: Bool = false, colorHex: String = Self.defaultColorHex) {
        self.type = type
        color = usesOwnColor ? ColorValue(stored: colorHex, fallback: Self.defaultColorHex) : nil
    }

    static func stored(in defaults: UserDefaults) -> MenuBarCatLook {
        MenuBarCatLook(type: MenuBarCatType(rawValue: defaults.string(forKey: DefaultsKey.menuBarCatType) ?? "")
                           ?? .standard,
                       usesOwnColor: defaults.bool(forKey: DefaultsKey.menuBarCatUsesCustomColor),
                       colorHex: defaults.string(forKey: DefaultsKey.menuBarCatColor) ?? defaultColorHex)
    }

    /// Whether the CPU number stays beside the cat.
    static func showsPercentage(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: DefaultsKey.menuBarCatShowsPercentage)
    }
}

/// How the cat moves at a CPU usage, calmest first.
enum MenuBarCatGait: Int, CaseIterable, Comparable {
    case rest, walk, trot, gallop

    static func < (left: MenuBarCatGait, right: MenuBarCatGait) -> Bool { left.rawValue < right.rawValue }

    /// The usage it starts at. An idle Mac reads 4 % one tick and 10 % the
    /// next (see `MenuBarSpacingSupport.compactMinimumDigits`), so the walk
    /// starts clear of that, with room for `margin` on both sides. Trot and
    /// gallop are a matter of taste: light work walks, more of it trots, and
    /// a Mac that is more than half busy gallops.
    var start: Double {
        switch self {
        case .rest: return 0
        case .walk: return 0.15
        case .trot: return 0.30
        case .gallop: return 0.55
        }
    }

    /// How far past a boundary a reading has to be to change the gait, so
    /// one that hovers there does not make the cat change its mind.
    static let margin = 0.03

    static func gait(for usage: Double, from current: MenuBarCatGait) -> MenuBarCatGait {
        if let faster = allCases.last(where: { $0 > current && usage >= $0.start + margin }) { return faster }
        guard usage < current.start - margin else { return current }
        return allCases.last { $0 < current && usage >= $0.start - margin } ?? .rest
    }

    /// Beats a second, which is what the eye takes for speed: one at no
    /// usage, six at full, and every percent in between counts the same.
    static func cadence(for usage: Double) -> Double {
        1 + 5 * MenuBarUsageBarSupport.clampedFraction(usage)
    }

    /// Legs that take turns swing twice a stride. A gallop is one bound.
    private var beats: Double { self == .gallop ? 1 : 2 }

    /// What every display can show in a second. The cat gets there at full
    /// usage, and each beat has as many pictures as that leaves for it.
    /// Decoration on the notch keeps to half of that (`NotchDecorativeClock`)
    /// to spare WindowServer. The cat shows no more than that up to 40 %
    /// usage, though only the walk asks for so few: a gait asks for what its
    /// fastest stride needs. At full usage half would leave five pictures of
    /// a bound, and legs that jump instead of run.
    private static let highestRate: Double = 60
    private static let picturesPerBeat = (highestRate / cadence(for: 1)).rounded(.down)

    /// Seconds a stride takes.
    func strideDuration(for usage: Double) -> TimeInterval { beats / Self.cadence(for: usage) }

    /// The most pictures a second it ever shows: its stride at the highest
    /// usage it is still used for.
    var fastestRate: Double {
        guard let clip else { return 0 }
        let next = Self.allCases.first { $0 > self }
        return clip.rate / strideDuration(for: next.map { $0.start + Self.margin } ?? 1)
    }

    /// One stride, or nil for a cat that is not going anywhere.
    var clip: MenuBarCatClip? { Self.clips[self] }

    /// The way into this gait out of another one. Both go on, counted in
    /// strides, while one turns into the other between two times.
    func clip(from start: TimeInterval, to end: TimeInterval, outOf last: (TimeInterval) -> MenuBarCatPose) -> MenuBarCatClip? {
        guard let stride, let clip else { return nil }
        return stride.clip(from: start, to: end, pictures: Int(((end - start) * clip.rate).rounded(.up)))
            .coming(outOf: { last(start + $0) }, over: end - start)
    }

    var stride: MenuBarCatStride? {
        switch self {
        case .rest: return nil
        case .walk: return .walk
        case .trot: return .trot
        case .gallop: return .gallop
        }
    }

    private static let clips = Dictionary(uniqueKeysWithValues: allCases.compactMap { gait in
        gait.stride.map { (gait, $0.clip(pictures: Int(gait.beats * picturesPerBeat))) }
    })
}

/// What the cat goes by.
struct MenuBarCatReading: Equatable {
    var usage: Double
    /// When the CPU was read. The same time is the same reading again. Nil
    /// for a usage that nobody measured, which the cat takes at its word.
    var readAt: TimeInterval?
}

/// Decides what the cat does from one CPU reading to the next. Nothing is
/// left to chance: a cat has reasons, and `next(after:)` holds them. What it
/// does follows from what it did last and how much energy it has left, which
/// is what the CPU made it run and what it slept. It keeps no timer: an act
/// that is due waits for the reading the monitor takes anyway.
struct MenuBarCatDirector {
    enum Scene: Equatable {
        /// With how it took off, unless it was running before.
        case running(MenuBarCatGait, strideDuration: TimeInterval, takeoff: MenuBarCatTakeoff?)
        case sitting
        case sleeping
        case acting(MenuBarCatAct, since: TimeInterval)
    }

    /// How long a rested cat can sit around, in seconds. Four minutes have
    /// room for each of its games once before it is sleepy.
    static let stamina: TimeInterval = 240
    /// Seconds awake that a second of sleep makes up for. Real cats sleep
    /// twice as long as they are up; this one is there to be watched, so a
    /// nap takes a minute at most.
    static let recovery: Double = 4
    /// How long it sits, or sleeps, before it does something of its own
    /// accord: the first when rested, the second when worn out. A Mac is
    /// rarely quiet for long, so there has to be something to see soon.
    static let rest: ClosedRange<TimeInterval> = 8...20
    /// The pause before something that the last act led to.
    static let moment: TimeInterval = 1
    /// Seconds from one bird to the next. A pounce is the longest thing the
    /// cat has to be drawn for while the CPU is busy, and a rare sight is a
    /// better one.
    static let birds: TimeInterval = 20
    /// Seconds a cat stays clean. If it was disturbed at washing, it does not
    /// start over the moment it sits again: with a load that comes and goes
    /// it would be drawn washing all the time, and never get to the end.
    /// With 10 s or less that still happens under a load that is back every
    /// 13 s; from 15 s on the exact value makes no difference to the work.
    static let clean: TimeInterval = 20

    private struct Doing {
        let act: MenuBarCatAct
        let since: TimeInterval
        var end: TimeInterval { since + act.duration }
    }

    private var gait = MenuBarCatGait.rest
    /// The usage it went by last.
    private var usage: Double = 0
    /// The reading that was the first to ask for a slower gait.
    private var lull: TimeInterval?
    private var lastLook: TimeInterval?
    private var takeoff: MenuBarCatTakeoff?
    private var lastPounce: TimeInterval?
    private var lastWash: TimeInterval?
    /// What is left of `stamina`.
    private var energy = Self.stamina
    /// What the quiet cat is at or did last.
    private var doing: Doing?
    /// How many of its games it has had enough of since it last slept.
    private var gamesPlayed = 0

    private var isAsleep: Bool { doing?.act.restingPose == .sleeping }

    /// - Parameter acts: False for a cat that does nothing of its own accord,
    ///   to save power or because nobody sees it. It still gets up, sits
    ///   down, gets tired and sleeps.
    mutating func scene(after reading: MenuBarCatReading, at now: TimeInterval, acts: Bool) -> Scene {
        usage = usage(after: reading)
        let before = gait
        gait = .gait(for: usage, from: before)
        let strideDuration = gait.strideDuration(for: usage)
        spend(max(0, now - (lastLook ?? now)), cadence: MenuBarCatGait.cadence(for: usage))
        let isFirst = lastLook == nil
        lastLook = now

        guard gait == .rest else {
            doing = nil
            if gait != before { takeoff = nil }
            if !isFirst, let style = takeoffStyle(from: before, at: now, acts: acts) {
                takeoff = MenuBarCatTakeoff(style: style, gait: gait, strideDuration: strideDuration, since: now)
                if style == .pounce { lastPounce = now }
            }
            return .running(gait, strideDuration: strideDuration, takeoff: takeoff)
        }
        takeoff = nil
        if before != .rest { return perform(.settle, at: now) }
        let last = doing ?? Doing(act: .settle, since: now - MenuBarCatAct.settle.duration)
        doing = last
        if now < last.end { return .acting(last.act, since: last.since) }

        if acts {
            let next = next(after: last.act, at: now)
            if now >= last.end + next.pause { return perform(next.act, at: now) }
        } else if isAsleep ? energy >= Self.stamina : energy <= 0 {
            // Nobody to put on a show for: it wakes and falls asleep as is.
            let change = isAsleep ? MenuBarCatAct.stretch : .doze
            _ = perform(change, at: now - change.duration)
        }
        return isAsleep ? .sleeping : .sitting
    }

    /// Carries a running cat over the breaths a busy CPU takes. When the
    /// usage falls it slows down at once, but it only stops or changes to a
    /// slower gait when the next reading asks for one too. Otherwise a load
    /// that comes and goes would have it sit down and get up, and be drawn
    /// doing so, all the time.
    private mutating func usage(after reading: MenuBarCatReading) -> Double {
        let next = MenuBarUsageBarSupport.clampedFraction(reading.usage)
        guard let readAt = reading.readAt, .gait(for: next, from: gait) < gait, lull ?? readAt == readAt else {
            lull = nil
            return next
        }
        lull = readAt
        return min(usage, gait.start)
    }

    /// It pounces when the CPU jumps, which is more than one gait at once,
    /// and there is a bird.
    private func takeoffStyle(from before: MenuBarCatGait, at now: TimeInterval, acts: Bool) -> MenuBarCatTakeoff.Style? {
        let isJump = gait.rawValue > before.rawValue + 1
        if acts, isJump, now >= (lastPounce ?? -.infinity) + Self.birds { return .pounce }
        return before == .rest ? .rise : nil
    }

    /// Sleep gives energy. Sitting takes it by the second, running by the
    /// beat, so a cat that had to gallop is tired soon.
    private mutating func spend(_ time: TimeInterval, cadence: Double) {
        let change = gait != .rest ? -time * cadence : isAsleep ? time * Self.recovery : -time
        energy = min(Self.stamina, max(0, energy + change))
    }

    private mutating func perform(_ act: MenuBarCatAct, at time: TimeInterval) -> Scene {
        if let game = MenuBarCatAct.games.firstIndex(of: act) { gamesPlayed = game + 1 }
        if act == .doze { gamesPlayed = 0 }
        if act == .groom { lastWash = time }
        doing = Doing(act: act, since: time)
        return .acting(act, since: time)
    }

    /// What a cat does after what it just did, and how long it waits.
    private func next(after act: MenuBarCatAct, at now: TimeInterval) -> (act: MenuBarCatAct, pause: TimeInterval) {
        let tiredness = 1 - energy / Self.stamina
        let rest = Self.rest.lowerBound + (Self.rest.upperBound - Self.rest.lowerBound) * tiredness
        switch act {
        // Sleeps until it is rested, and stretches when it gets up.
        case .doze, .snore: return energy < Self.stamina ? (.snore, rest) : (.stretch, Self.moment)
        // A cat washes after a run and when it wakes up. It also washes when
        // a game did not end well, as if that had been the plan all along.
        case .settle, .stretch, .hunt, .chaseTail, .pushCup, .roll:
            return (.groom, now < (lastWash ?? -.infinity) + Self.clean ? rest : Self.moment)
        // Clean and rested, it is content, which its tail shows, until
        // something catches its eye. Clean and tired, it goes to sleep.
        case .groom: return game == nil ? (.doze, Self.moment) : (.swish, Self.moment)
        case .swish: return (.blink, rest / 2)
        case .blink: return (.glance, Self.moment)
        case .glance: return (game ?? .groom, Self.moment)
        }
    }

    /// What it is in the mood for: calmer games the more tired it is, none
    /// twice before it has slept, and nothing when only sleep is left.
    private var game: MenuBarCatAct? {
        let games = MenuBarCatAct.games
        let choice = max(gamesPlayed, Int((1 - energy / Self.stamina) * Double(games.count)))
        return games.indices.contains(choice) ? games[choice] : nil
    }
}

extension MenuBarCatDirector.Scene {
    /// What is on screen while nothing plays: before an animation starts,
    /// after an act is over, and always for someone who asked for no motion.
    var stillPose: MenuBarCatPose {
        switch self {
        case let .running(gait, _, _): return gait.clip?.poses.first ?? .sitting
        case .sitting: return .sitting
        case .sleeping: return .sleeping
        case let .acting(act, _): return act.restingPose
        }
    }
}
