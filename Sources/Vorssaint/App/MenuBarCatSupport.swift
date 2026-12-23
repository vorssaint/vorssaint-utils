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

    var stride: MenuBarCatStride? {
        switch self {
        case .rest: return nil
        case .walk: return .walk
        case .trot: return .trot
        case .gallop: return .gallop
        }
    }

    private static let clips = Dictionary(uniqueKeysWithValues: allCases.compactMap { gait in
        // Ten pictures of the gallop are sixty a second at full usage, which
        // every display shows. The slower strides have time for more.
        gait.stride.map { (gait, $0.clip(pictures: gait == .gallop ? 10 : 16)) }
    })
}

/// Decides what the cat does from one CPU reading to the next. Nothing is
/// left to chance: a cat has reasons, and `next(after:)` holds them. What it
/// does follows from what it did last and how much energy it has left, which
/// is what the CPU made it run and what it slept. It keeps no timer: an act
/// that is due waits for the reading the monitor takes anyway.
struct MenuBarCatDirector {
    enum Scene: Equatable {
        /// With the pounce it took off with, if it did.
        case running(MenuBarCatGait, strideDuration: TimeInterval, pounce: MenuBarCatPounce?)
        case sitting
        case sleeping
        case acting(MenuBarCatAct, since: TimeInterval)
    }

    /// How long a rested cat can sit around, in seconds. Four minutes have
    /// room for each of its games once before it is sleepy.
    static let stamina: TimeInterval = 240
    /// Seconds awake that a second of sleep makes up for. Real cats sleep
    /// twice as long as they are up; this one is there to be watched.
    static let recovery: Double = 2
    /// How long it sits, or sleeps, before it does something of its own
    /// accord: the first when rested, the second when worn out. It holds
    /// still then, which costs nothing and distracts nobody.
    static let rest: ClosedRange<TimeInterval> = 20...45
    /// The pause before something that the last act led to.
    static let moment: TimeInterval = 1

    private struct Doing {
        let act: MenuBarCatAct
        let since: TimeInterval
        var end: TimeInterval { since + act.duration }
    }

    private var gait = MenuBarCatGait.rest
    private var lastReading: TimeInterval?
    private var pounce: MenuBarCatPounce?
    /// What is left of `stamina`.
    private var energy = Self.stamina
    /// What the quiet cat is at or did last.
    private var doing: Doing?
    /// How many of its games it has had enough of since it last slept.
    private var gamesPlayed = 0

    private var isAsleep: Bool { doing?.act.restingPose == .sleeping }

    /// - Parameter acts: False keeps a quiet cat still, for Reduce Motion
    ///   and Low Power Mode. It still gets tired and sleeps.
    mutating func scene(usage: Double, at now: TimeInterval, acts: Bool) -> Scene {
        let usage = MenuBarUsageBarSupport.clampedFraction(usage)
        let before = gait
        gait = .gait(for: usage, from: before)
        let strideDuration = gait.strideDuration(for: usage)
        spend(max(0, now - (lastReading ?? now)), cadence: MenuBarCatGait.cadence(for: usage))
        // More than one gait at once is a jump, unless there was no reading
        // to jump from.
        let jumps = lastReading != nil && gait.rawValue > before.rawValue + 1
        lastReading = now

        guard gait == .rest else {
            doing = nil
            if jumps, acts { pounce = MenuBarCatPounce(gait: gait, strideDuration: strideDuration, since: now) }
            return .running(gait, strideDuration: strideDuration, pounce: pounce)
        }
        pounce = nil
        if before != .rest, acts { return perform(.settle, at: now) }
        let last = doing ?? Doing(act: .settle, since: now - MenuBarCatAct.settle.duration)
        doing = last
        if now < last.end { return .acting(last.act, since: last.since) }

        if acts {
            let next = next(after: last.act)
            if now >= last.end + next.pause { return perform(next.act, at: now) }
        } else if isAsleep ? energy >= Self.stamina : energy <= 0 {
            // Nobody to put on a show for: it wakes and falls asleep as is.
            let change = isAsleep ? MenuBarCatAct.stretch : .doze
            _ = perform(change, at: now - change.duration)
        }
        return isAsleep ? .sleeping : .sitting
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
        doing = Doing(act: act, since: time)
        return .acting(act, since: time)
    }

    /// What a cat does after what it just did, and how long it waits.
    private func next(after act: MenuBarCatAct) -> (act: MenuBarCatAct, pause: TimeInterval) {
        let tiredness = 1 - energy / Self.stamina
        let rest = Self.rest.lowerBound + (Self.rest.upperBound - Self.rest.lowerBound) * tiredness
        switch act {
        // Sleeps until it is rested, and stretches when it gets up.
        case .doze, .snore: return energy < Self.stamina ? (.snore, rest) : (.stretch, Self.moment)
        // A cat washes when it wakes up. It also washes when a game did not
        // end well, as if that had been the plan all along.
        case .stretch, .hunt, .chaseTail, .pushCup, .roll: return (.groom, Self.moment)
        // Clean and rested, it sits until something catches its eye. Tired,
        // it washes once more and goes to sleep.
        case .settle: return game == nil ? (.groom, Self.moment) : (.glance, rest)
        case .groom: return game == nil ? (.doze, Self.moment) : (.glance, rest)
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
