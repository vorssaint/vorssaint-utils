// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// What the cat does when the CPU has nothing for it. When and why it does
/// it is up to `MenuBarCatDirector`.
enum MenuBarCatAct: CaseIterable {
    /// Coming to a stop after a run.
    case settle
    case groom, swish, blink, glance
    case hunt, chaseTail, pushCup, roll
    /// Falling asleep, snoring once it is, and getting up again.
    case doze, snore, stretch

    /// The ones it does for fun, wildest first.
    static let games: [MenuBarCatAct] = [.hunt, .chaseTail, .pushCup, .roll]

    var duration: TimeInterval { clip.duration }

    /// How the cat stays when the act is over.
    var restingPose: MenuBarCatPose { self == .doze || self == .snore ? .sleeping : .sitting }

    var clip: MenuBarCatClip { Self.clips[self]! }

    private static let clips = Dictionary(uniqueKeysWithValues: allCases.map { act in
        let score = act.score, rate = MenuBarCatClip.filmRate
        // Enough to reach the last key, which is the pose the cat rests in.
        let frames = Int((Double(score.length) * rate).rounded(.up)) + 1
        return (act, MenuBarCatClip(poses: (0..<frames).map { score.pose(at: CGFloat($0) / CGFloat(rate)) },
                                    rate: rate))
    })

    private typealias Score = MenuBarCatScore

    private var score: Score {
        switch self {
        case .settle: return Self.settling
        case .blink: return Self.blinking
        case .glance: return Self.glancing
        case .groom: return Self.grooming
        case .swish: return Self.swishing
        case .stretch: return Self.stretching
        case .roll: return Self.rolling
        case .hunt: return Self.hunting
        case .chaseTail: return Self.chasing
        case .pushCup: return Self.pushing
        case .doze: return Self.dozing
        case .snore: return Self.snoring
        }
    }

    // MARK: Scores

    private static let sit = MenuBarCatPose.sitting

    /// Seconds a running cat needs to come to a stop.
    private static let braking: CGFloat = 0.6

    /// The two halves of `settle`: coming to a stop, which looks different
    /// each time, and sitting down, which never does.
    static let (stopping, sittingDown) = settle.clip.split(at: TimeInterval(braking))

    /// Coming to a stop out of the run it is in.
    /// - Parameters:
    ///   - run: The run by the strides it makes from now on.
    ///   - pace: Strides a second it goes at now. It loses them evenly.
    static func stopping(outOf run: (Double) -> MenuBarCatPose, at pace: Double) -> MenuBarCatClip {
        let braking = Double(braking)
        return stopping.coming(outOf: { run(pace * $0 * (1 - $0 / braking / 2)) }, over: braking)
    }

    /// Takes two last slow steps and sits down.
    private static let settling: Score = {
        let steps: CGFloat = 0.7, stop = braking
        func stepping(_ time: CGFloat) -> MenuBarCatPose {
            let left = 1 - time / stop
            return MenuBarCatStride.walk.pose(at: steps * (1 - left * left))
        }
        return Score(keys: [(0, stepping(0)), (stop, stepping(stop)), (1.3, sit)]) { time, pose in
            if time < stop { pose = stepping(time) }
        }
    }()

    /// Looks one way, then the other, with a flick of the tail.
    private static let glancing: Score = {
        let left = sit.with { $0.gaze.x = -1; $0.head.x -= 1.3; $0.tilt = 0.1 }
        let right = sit.with { $0.gaze = CGPoint(x: 1, y: 0.3); $0.head.x += 1.5; $0.head.y += 0.4; $0.tilt = -0.06 }
        return Score(keys: [(0, sit), (0.3, left), (1, left), (1.3, right), (2, right), (2.6, sit)]) { time, pose in
            pose.tailTip.x += 1.8 * sin(time * 5) * min(1, time * 2, max(0, 2.6 - time) * 2)
            if (1.1...1.2).contains(time) || (2.2...2.3).contains(time) { pose.eyes = 0 }
            // An ear hears something before the head turns there.
            if (0.75...0.9).contains(time) { pose.ears = 0.5 }
        }
    }()

    /// Closes its eyes slowly and opens them again, which is how a cat smiles,
    /// while the end of its tail has a life of its own.
    private static let blinking = Score(keys: [
        (0, sit), (0.6, sit.with { $0.eyes = 0; $0.head.y -= 0.3 }), (1.1, sit.with { $0.eyes = 0; $0.head.y -= 0.3 }),
        (1.8, sit), (2.6, sit),
    ]) { time, pose in
        pose.tailTip.y += 2.4 * sin(time * 5) * min(1, time, max(0, 2.5 - time))
        if (2...2.1).contains(time) { pose.ears = 0.4 }
    }

    /// Licks a paw and washes behind an ear with it.
    private static let grooming: Score = {
        let lick = sit.with {
            $0.pawAtFace = true
            $0.nearFront = .init(paw: CGPoint(x: 18.6, y: 9.4), bend: 1.3)
            $0.head = CGPoint(x: 17.4, y: 12)
            $0.tilt = -0.22
            $0.eyes = 0
        }
        let ear = lick.with { $0.nearFront.paw = CGPoint(x: 20.2, y: 14.6); $0.tilt = -0.34 }
        let down = lick.with { $0.nearFront.paw = CGPoint(x: 20.6, y: 10.4) }
        return Score(keys: [(0, sit), (0.4, lick), (1.9, lick), (2.2, ear), (2.5, down), (2.8, ear),
                            (3.1, lick), (3.7, sit)]) { time, pose in
            guard (0.4...1.9).contains(time) else { return }
            pose.nearFront.paw.y += 0.7 * sin(time * 15)
            pose.head.y += 0.35 * sin(time * 15 + 1.5)
        }
    }()

    /// Lets its tail wander: up, slowly from side to side with the tip
    /// trailing behind, and down again with a little tap.
    private static let swishing: Score = {
        let lift: CGFloat = 0.8, sweep: CGFloat = 1.6, sweeps: CGFloat = 2.5
        let down = lift + sweep * sweeps, tap = down + 0.7
        let raised = sit.with { $0.tailMiddle = CGPoint(x: 0.4, y: 8); $0.tailTip = CGPoint(x: 1.6, y: 17) }
        let tapped = sit.with { $0.tailTip.y += 1.6 }
        return Score(keys: [(0, sit), (lift, raised), (down, raised), (tap, sit), (tap + 0.15, tapped),
                            (tap + 0.3, sit)]) { time, pose in
            guard (lift...down).contains(time) else { return }
            let turn = 2 * CGFloat.pi * (time - lift) / sweep
            // It starts and stops swinging where the keys have it.
            let swing = min(1, (time - lift) / 0.4, (down - time) / 0.4).eased
            pose.tailMiddle.x -= 1.1 * swing * sin(turn)
            pose.tailTip.x -= 3 * swing * sin(turn - 0.9)
            pose.tailTip.y -= 1.3 * swing * abs(sin(turn - 0.9))
            // The head goes along a little, as it does when a cat enjoys this.
            pose.head.x -= 0.25 * swing * sin(turn)
        }
    }()

    /// Opens its eyes, gets up into a long bow, yawns and sits.
    private static let stretching: Score = {
        let awake = MenuBarCatPose.sleeping.with { $0.eyes = 1; $0.head.y += 1.2 }
        let bow = MenuBarCatPose.bowing
        let yawn = bow.with { $0.mouth = 1; $0.head.y += 0.8; $0.tilt = 0.35 }
        return Score(keys: [(0, .sleeping), (0.4, awake), (1, awake), (1.7, bow), (2.1, yawn), (2.9, yawn),
                            (3.3, bow), (4.1, sit)]) { time, pose in
            if (0.6...0.75).contains(time) { pose.eyes = 0 }
            guard (2...3).contains(time) else { return }
            pose.nearFront.paw.x += 0.35 * sin(time * 26)
            pose.tailTip.x += 0.6 * sin(time * 20)
        }
    }()

    /// Flops onto its back, wriggles with all paws in the air and gets up as
    /// if that had been the plan.
    private static let rolling: Score = {
        let down = MenuBarCatPose.sleeping.with { $0.eyes = 1; $0.head.y += 1.2 }
        let back = MenuBarCatPose.onItsBack
        return Score(keys: [(0, sit), (0.5, down), (0.7, down), (1.1, back), (3.3, back), (3.7, down), (4.3, sit)]) { time, pose in
            let wriggle = min(1, max(0, time - 1) * 3, max(0, 3.4 - time) * 3)
            guard wriggle > 0 else { return }
            // The body sways one way while the paws row the other.
            let sway = sin(time * 6) * wriggle, row = time * 13
            pose.hip.x += 0.5 * sway
            pose.chest.x -= 0.4 * sway
            pose.tilt += 0.16 * sway
            pose.nearFront.paw = pose.nearFront.paw + CGPoint(x: 1.1 * sway, y: 1.1 * sin(row) * wriggle)
            pose.farFront.paw = pose.farFront.paw + CGPoint(x: 1.1 * sway, y: -1.1 * sin(row) * wriggle)
            pose.nearHind.paw = pose.nearHind.paw + CGPoint(x: -0.9 * sway, y: -0.9 * sin(row) * wriggle)
            pose.farHind.paw = pose.farHind.paw + CGPoint(x: -0.9 * sway, y: 0.9 * sin(row) * wriggle)
            pose.tailTip.y += 1.6 * sway
            if (2.1...2.6).contains(time) { pose.eyes = 0 }
        }
    }()

    /// Stalks a fly, leaps, misses, and ends up with it sitting on its head.
    private static let hunting: Score = {
        let crouch = MenuBarCatPose.crouching, leap = MenuBarCatPose.leaping
        let spotted = sit.with { $0.gaze = CGPoint(x: 1, y: 0.6); $0.head.x += 0.6 }
        let crossEyed = sit.with { $0.gaze = CGPoint(x: 0, y: 1); $0.head.y -= 0.3 }
        return Score(keys: [(0, sit), (0.5, spotted), (1, crouch), (2.2, crouch), (2.5, leap),
                            (2.75, leap.moved(x: 0.6, y: -1)), (3, crouch.moved(x: 5, y: 0)), (3.5, sit),
                            (4, crossEyed), (4.8, crossEyed), (5.1, sit)]) { time, pose in
            if (1.1...2.2).contains(time) {
                pose.hip.x += 0.6 * sin(time * 22)
                pose.tailTip.x += 1.4 * sin(time * 11)
            }
            if (4.3...4.45).contains(time) { pose.eyes = 0 }
            let landing = CGPoint(x: 16.6, y: 16.7)
            let fly: CGPoint
            switch time {
            case ..<2.4:
                fly = CGPoint(x: .mix(33, 26, min(1, time / 0.7)) + 0.9 * sin(time * 7), y: 11.5 + 1.8 * sin(time * 5))
            case ..<3.6:
                let escape = (time - 2.4) / 1.2
                fly = CGPoint(x: .mix(26, landing.x, escape) + 1.2 * sin(escape * 2 * .pi),
                              y: .mix(11.5, landing.y + 1.9, min(1, escape * 1.6)))
            case ..<4.8:
                fly = landing
            default:
                fly = CGPoint(x: landing.x + (time - 4.8) * 20, y: landing.y + (time - 4.8) * 14)
            }
            pose.props = [.init(kind: .fly, at: fly)]
        }
    }()

    /// Goes round after its own tail and gets dizzy.
    private static let chasing: Score = {
        let start: CGFloat = 0.35, end: CGFloat = 2.6, round: CGFloat = 0.75
        func spinning(_ time: CGFloat) -> MenuBarCatPose {
            MenuBarCatStride.gallop.pose(at: time * 2.2).with {
                $0.tailMiddle = CGPoint(x: 0.5, y: 17)
                $0.tailTip = CGPoint(x: 13, y: 17.4)
                $0.gaze = CGPoint(x: -1, y: 0.4)
                $0.facing = cos(2 * .pi * time / round)
            }
        }
        // It has spotted its tail and winds up for it.
        let spotted = sit.with { $0.gaze = CGPoint(x: -1, y: -0.4); $0.head.x -= 1; $0.tilt = 0.12; $0.tailTip.y += 3 }
        return Score(keys: [(0, sit), (0.15, spotted), (start, spinning(0)), (end, spinning(end - start)),
                            (end + 0.25, sit), (3.6, sit)]) { time, pose in
            if (start..<end).contains(time) { pose = spinning(time - start) }
            guard time >= end else { return }
            let dizzy = max(0, 3.5 - time) * min(1, (time - end) / 0.25), whirl = time * 13
            pose.head.x += dizzy * sin(whirl)
            pose.tilt += 0.25 * dizzy * sin(whirl)
            pose.gaze = CGPoint(x: dizzy * cos(whirl), y: dizzy * sin(whirl))
        }
    }()

    /// Nudges a cup, looks as if nothing happened, and pushes it off.
    private static let pushing: Score = {
        let look = sit.with { $0.gaze = CGPoint(x: 1, y: -0.6); $0.head.x += 0.9; $0.head.y -= 0.4 }
        func push(to x: CGFloat) -> MenuBarCatPose {
            // The shoulder goes along, so the leg keeps its length.
            let lean = max(0, x - 20.6) * 0.75
            return look.with {
                $0.nearFront = .init(paw: CGPoint(x: x, y: 3.4), bend: -0.5)
                $0.chest = CGPoint(x: $0.chest.x + lean, y: $0.chest.y - lean * 0.3)
                $0.head = CGPoint(x: $0.head.x + 0.4 + lean * 0.8, y: $0.head.y - lean * 0.5)
            }
        }
        return Score(keys: [(0, sit), (0.5, look), (0.9, look), (1.2, push(to: 21)), (1.4, push(to: 22)),
                            (1.7, look), (2.1, sit), (2.7, sit), (3, push(to: 22)), (3.4, push(to: 24.6)),
                            (3.8, look), (4.3, sit), (5, sit)]) { time, pose in
            if (4.4...4.55).contains(time) { pose.eyes = 0 }
            let nudged = 23.4 + min(1, max(0, time - 1.25) / 0.15) + 2.6 * min(1, max(0, time - 3) / 0.4)
            let falling = max(0, time - 3.35)
            guard falling < 0.5 else { return }
            pose.props = [.init(kind: .cup, at: CGPoint(x: nudged + falling * 1.5, y: 0.5 - 40 * falling * falling),
                                opacity: min(1, time / 0.3), turn: -falling * 5)]
        }
    }()

    /// Nods off, catches itself, and lies down.
    private static let dozing = Score(keys: [
        (0, sit), (0.4, sit.with { $0.eyes = 0; $0.head.y -= 0.8 }), (0.7, sit.with { $0.eyes = 0.6 }),
        (1.6, .sleeping),
    ])

    private static let snoring: Score = {
        let asleep = MenuBarCatPose.sleeping
        let breathIn = asleep.with { $0.arch += 0.35; $0.head.y += 0.25 }
        return Score(keys: [(0, asleep), (0.9, breathIn), (1.9, asleep), (3.6, asleep)]) { time, pose in
            pose.props = (0..<3).compactMap { index in
                let drift = (time - 0.3 - CGFloat(index) * 0.7) / 1.8
                guard drift > 0, drift < 1 else { return nil }
                return .init(kind: .snore, at: CGPoint(x: 23.2 + 3.2 * drift + 0.5 * sin(drift * 9), y: 9 + 7.2 * drift),
                             size: 1.2 + 1.7 * drift, opacity: sin(.pi * drift))
            }
        }
    }()
}

/// How the cat gets from where it is into its run. The last picture leads
/// into the first of the stride.
struct MenuBarCatTakeoff: Equatable {
    enum Style {
        /// It gets up and goes.
        case rise
        /// The CPU jumps: a bird lands in front of the cat, it ducks,
        /// wiggles, springs, and gathers speed until it runs as fast as the
        /// CPU has it.
        case pounce
    }

    let style: Style
    let gait: MenuBarCatGait
    let strideDuration: TimeInterval
    let since: TimeInterval

    private static let risen: CGFloat = 0.5
    private static let ducked: CGFloat = 0.2, spring: CGFloat = 0.5, landing: CGFloat = 0.74
    /// Where in the stride it comes down: stretched out, as it sprang.
    private static let landingPhase = MenuBarCatStride.stretched

    /// The strides from the landing to the start of the third one.
    private static let runUp = 2 - landingPhase
    private var slow: CGFloat { 1 / gait.strideDuration(for: 0) }
    private var fast: CGFloat { 1 / strideDuration }
    /// Speed grows evenly from the slowest pace to that of the run.
    private var runUpTime: CGFloat { 2 * Self.runUp / (slow + fast) }

    var duration: TimeInterval { style == .rise ? Self.risen : Self.landing + runUpTime }
    var end: TimeInterval { since + duration }

    /// - Parameter start: The pose the cat is in.
    func clip(from start: MenuBarCatPose) -> MenuBarCatClip {
        guard let stride = gait.stride, let run = gait.clip else { return MenuBarCatClip(poses: [start], rate: 1) }
        // A pounce ends in a run and has as many pictures as that.
        let wanted = style == .rise ? MenuBarCatClip.filmRate : run.rate / strideDuration
        let count = (duration * wanted).rounded(.up), rate = count / duration
        let score = style == .rise ? rising(from: start, into: stride) : pouncing(from: start, into: stride)
        return MenuBarCatClip(poses: (0..<Int(count)).map { score.pose(at: CGFloat($0) / rate) }, rate: rate)
    }

    private func rising(from start: MenuBarCatPose, into stride: MenuBarCatStride) -> MenuBarCatScore {
        let standing = (at: Self.risen, pose: stride.pose(at: 0))
        // On its back it has to turn over first.
        let isOnItsBack = start.nearHind.paw.y > start.hip.y
        return MenuBarCatScore(keys: [(0, start)] + (isOnItsBack ? [(Self.risen / 2, .crouching)] : []) + [standing])
    }

    private func pouncing(from start: MenuBarCatPose, into stride: MenuBarCatStride) -> MenuBarCatScore {
        let duck = MenuBarCatPose.crouching.with { $0.gaze = CGPoint(x: 1, y: -0.2); $0.hip.y += 0.6; $0.head.y -= 0.6 }
        let landed = stride.pose(at: Self.landingPhase)
        return MenuBarCatScore(keys: [(0, start), (Self.ducked, duck), (Self.spring, duck), (0.62, .leaping),
                                      (Self.landing, landed), (duration, stride.pose(at: 0))]) { time, pose in
            if (Self.ducked..<Self.spring).contains(time) {
                pose.hip.x += 0.6 * sin(time * 42)
                pose.tailTip.x += 1.4 * sin(time * 21)
            }
            if time >= Self.landing {
                let running = time - Self.landing
                pose = stride.pose(at: Self.landingPhase + running * (slow + (fast - slow) * running / runUpTime / 2))
            }
            let perch = CGPoint(x: 26.6, y: 2.6), landing = min(1, time / 0.16), flight = max(0, time - 0.44)
            guard flight < 0.4 else { return }
            pose.props.append(.init(kind: .bird(wings: landing < 1 || flight > 0 ? cos(time * 50) : 0),
                                at: CGPoint(x: perch.x + 3 * (1 - landing) + 14 * flight,
                                            y: perch.y + 9 * (1 - landing) + 48 * flight),
                                opacity: landing))
        }
    }
}

/// Key poses on a time line in seconds, eased from one to the next, and the
/// quick details that ride on top of them.
private struct MenuBarCatScore {
    let keys: [(at: CGFloat, pose: MenuBarCatPose)]
    var detail: (CGFloat, inout MenuBarCatPose) -> Void = { _, _ in }

    var length: CGFloat { keys[keys.count - 1].at }

    func pose(at time: CGFloat) -> MenuBarCatPose {
        var pose = keys[keys.count - 1].pose
        if let next = keys.firstIndex(where: { $0.at > time }), next > 0 {
            let from = keys[next - 1], to = keys[next]
            let t = (time - from.at) / (to.at - from.at)
            pose = .mix(from.pose, to.pose, t.eased)
        }
        detail(time, &pose)
        return pose
    }
}

// MARK: - Key poses

extension MenuBarCatPose {
    static let sitting = MenuBarCatPose().with {
        $0.hip = CGPoint(x: 11.2, y: 5)
        $0.chest = CGPoint(x: 14.6, y: 8.4)
        $0.arch = 0.1
        $0.haunch = 4
        $0.head = CGPoint(x: 16.6, y: 12.7)
        $0.nearFront = Leg(paw: CGPoint(x: 16.2, y: ground), bend: 0.1)
        $0.farFront = Leg(paw: CGPoint(x: 18.2, y: ground), bend: 0.1)
        $0.nearHind = Leg(paw: CGPoint(x: 12.8, y: ground), bend: -0.4)
        $0.farHind = Leg(paw: CGPoint(x: 13.6, y: ground), bend: -0.4)
        $0.tailMiddle = CGPoint(x: -2.6, y: 0.6)
        $0.tailTip = CGPoint(x: -1.2, y: 9.4)
    }

    static let sleeping = MenuBarCatPose().with {
        $0.hip = CGPoint(x: 9.6, y: 4.6)
        $0.chest = CGPoint(x: 16.2, y: 4)
        $0.arch = 0.8
        $0.haunch = 3.9
        $0.head = CGPoint(x: 20.4, y: 4.9)
        $0.tilt = -0.16
        $0.eyes = 0
        $0.nearFront = Leg(paw: CGPoint(x: 17.6, y: ground), bend: 0)
        $0.farFront = Leg(paw: CGPoint(x: 18.6, y: ground), bend: 0)
        $0.nearHind = Leg(paw: CGPoint(x: 11.8, y: ground), bend: 0)
        $0.farHind = Leg(paw: CGPoint(x: 12.6, y: ground), bend: 0)
        $0.tailMiddle = CGPoint(x: 0.4, y: 0.4)
        $0.tailTip = CGPoint(x: 12.4, y: 1.7)
    }

    /// Belly up, with the top of its head pointing away from the body.
    fileprivate static let onItsBack = MenuBarCatPose().with {
        $0.hip = CGPoint(x: 9.2, y: 4.7)
        $0.chest = CGPoint(x: 15.8, y: 4.6)
        $0.arch = -0.2
        $0.haunch = 3.5
        $0.head = CGPoint(x: 20.6, y: 5.9)
        $0.tilt = -1.7
        $0.mouth = 0.35
        $0.nearFront = Leg(paw: CGPoint(x: 15.4, y: 10.4), bend: -1)
        $0.farFront = Leg(paw: CGPoint(x: 18.2, y: 11), bend: -1)
        $0.nearHind = Leg(paw: CGPoint(x: 7.2, y: 10.6), bend: 1.2)
        $0.farHind = Leg(paw: CGPoint(x: 10.4, y: 10.8), bend: 1.2)
        $0.tailMiddle = CGPoint(x: 0.6, y: 0.8)
        $0.tailTip = CGPoint(x: -2.4, y: 3.4)
    }

    fileprivate static let bowing = MenuBarCatPose().with {
        $0.hip = CGPoint(x: 9.4, y: 9.2)
        $0.chest = CGPoint(x: 16.6, y: 4.6)
        $0.arch = -0.5
        $0.haunch = 3.4
        $0.head = CGPoint(x: 20.6, y: 7)
        $0.tilt = 0.18
        $0.eyes = 0
        $0.nearFront = Leg(paw: CGPoint(x: 24.4, y: ground), bend: -0.2)
        $0.farFront = Leg(paw: CGPoint(x: 25.4, y: ground), bend: -0.2)
        $0.nearHind = Leg(paw: CGPoint(x: 7.8, y: ground), bend: -0.8)
        $0.farHind = Leg(paw: CGPoint(x: 10, y: ground), bend: -0.8)
        $0.tailMiddle = CGPoint(x: -1.6, y: 13.6)
        $0.tailTip = CGPoint(x: 2.8, y: 18.4)
    }

    fileprivate static let crouching = MenuBarCatPose().with {
        $0.hip = CGPoint(x: 6.6, y: 6)
        $0.chest = CGPoint(x: 13.2, y: 4.3)
        $0.arch = 0.3
        $0.haunch = 3.6
        $0.head = CGPoint(x: 17.4, y: 6.4)
        $0.tilt = 0.12
        $0.nearFront = Leg(paw: CGPoint(x: 15.6, y: ground), bend: 0.3)
        $0.farFront = Leg(paw: CGPoint(x: 17.2, y: ground), bend: 0.3)
        $0.nearHind = Leg(paw: CGPoint(x: 6.6, y: ground), bend: -0.9)
        $0.farHind = Leg(paw: CGPoint(x: 8.4, y: ground), bend: -0.9)
        $0.tailMiddle = CGPoint(x: -2.4, y: 4.6)
        $0.tailTip = CGPoint(x: -1.6, y: 11.6)
    }

    fileprivate static let leaping = MenuBarCatPose().with {
        $0.hip = CGPoint(x: 11.4, y: 8.6)
        $0.chest = CGPoint(x: 18.4, y: 11)
        $0.arch = -0.2
        $0.haunch = 3
        $0.head = CGPoint(x: 22.4, y: 13)
        $0.tilt = 0.2
        $0.nearFront = Leg(paw: CGPoint(x: 25.4, y: 9), bend: -0.4)
        $0.farFront = Leg(paw: CGPoint(x: 27.4, y: 10.6), bend: -0.4)
        $0.nearHind = Leg(paw: CGPoint(x: 6, y: 3.4), bend: 0.4)
        $0.farHind = Leg(paw: CGPoint(x: 7.8, y: 2.4), bend: 0.4)
        $0.tailMiddle = CGPoint(x: 1, y: 10.4)
        $0.tailTip = CGPoint(x: -1.8, y: 6.6)
    }
}
