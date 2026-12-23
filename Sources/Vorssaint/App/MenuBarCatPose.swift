// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Where every joint of the menu bar cat is, in points. The cat faces right;
/// its body starts at 0 and its tail reaches into the negative, as far as
/// `MenuBarCatArtist.tailRoom`. A pose knows nothing about how a cat looks,
/// so each cat type has every movement.
struct MenuBarCatPose: Equatable {
    struct Leg: Equatable {
        var paw: CGPoint
        /// How far the joint leaves the straight line to the paw: a hock
        /// behind it is positive, a wrist ahead of it negative.
        var bend: CGFloat
    }

    /// Where a leg comes out of the body, as an offset from hip or chest.
    enum Root {
        static let nearHind = CGPoint(x: -0.6, y: -0.5), farHind = CGPoint(x: 0.9, y: -0.5)
        static let nearFront = CGPoint(x: 0.2, y: -0.5), farFront = CGPoint(x: 0.9, y: -0.5)
    }

    /// Something in the scene that is not the cat.
    struct Prop: Equatable {
        enum Kind: Equatable {
            case snore, fly, cup
            /// Wings folded at 0, up at 1 and down at -1.
            case bird(wings: CGFloat)
        }
        var kind: Kind
        var at: CGPoint
        var size: CGFloat = 1
        var opacity: CGFloat = 1
        var turn: CGFloat = 0
    }

    /// The height a standing paw's center rests at.
    static let ground: CGFloat = 1.5

    var hip = CGPoint(x: 9, y: 8.6)
    var chest = CGPoint(x: 18, y: 8.8)
    /// How far the back rounds up between hip and chest.
    var arch: CGFloat = 0.6
    var haunch: CGFloat = 3.2
    var head = CGPoint(x: 22.8, y: 12.6)
    var tilt: CGFloat = 0
    var nearFront = Leg(paw: CGPoint(x: 18.6, y: ground), bend: 0)
    var farFront = Leg(paw: CGPoint(x: 20.6, y: ground), bend: 0)
    var nearHind = Leg(paw: CGPoint(x: 8.2, y: ground), bend: -0.8)
    var farHind = Leg(paw: CGPoint(x: 10.6, y: ground), bend: -0.8)
    /// The tail leaves the body along the spine, bends toward the middle and
    /// ends at the tip.
    var tailMiddle = CGPoint(x: -2.6, y: 10)
    var tailTip = CGPoint(x: -1.4, y: 17.4)
    /// Where the eyes look, -1...1 on each axis.
    var gaze = CGPoint.zero
    /// 0 pricked, 1 laid back.
    var ears: CGFloat = 0
    /// 0 closed, 1 wide open.
    var eyes: CGFloat = 1
    /// 0 shut, 1 in a full yawn.
    var mouth: CGFloat = 0
    /// How it is turned, seen from the side: 1 faces right, -1 left, and in
    /// between it is on its way round.
    var facing: CGFloat = 1
    /// The near front paw passes in front of the face instead of behind it.
    var pawAtFace = false
    var props: [Prop] = []

    func with(_ change: (inout MenuBarCatPose) -> Void) -> MenuBarCatPose {
        var pose = self
        change(&pose)
        return pose
    }

    /// The whole cat, paws included, moved by an offset.
    func moved(x: CGFloat, y: CGFloat) -> MenuBarCatPose {
        with { pose in
            for point in Self.points { pose[keyPath: point].x += x; pose[keyPath: point].y += y }
        }
    }

    private static let legs: [WritableKeyPath<MenuBarCatPose, Leg>] = [
        \.nearFront, \.farFront, \.nearHind, \.farHind,
    ]
    private static let points: [WritableKeyPath<MenuBarCatPose, CGPoint>] =
        [\.hip, \.chest, \.head, \.tailMiddle, \.tailTip] + legs.map { $0.appending(path: \.paw) }
    private static let amounts: [WritableKeyPath<MenuBarCatPose, CGFloat>] =
        [\.facing, \.arch, \.haunch, \.tilt, \.gaze.x, \.gaze.y, \.ears, \.eyes, \.mouth] + legs.map { $0.appending(path: \.bend) }

    /// Bends every leg as far as its bones demand: they keep their length, so
    /// a paw close to the body folds the joint and one far away straightens it.
    func jointed() -> MenuBarCatPose {
        with { pose in
            pose.nearHind.bend = Self.bend(from: hip + Root.nearHind, to: nearHind.paw)
            pose.farHind.bend = Self.bend(from: hip + Root.farHind, to: farHind.paw)
            pose.nearFront.bend = -Self.bend(from: chest + Root.nearFront, to: nearFront.paw)
            pose.farFront.bend = -Self.bend(from: chest + Root.farFront, to: farFront.paw)
        }
    }

    /// Two equal bones that together reach as far as a leg does at full
    /// stretch. The body hides the rest of a leg folded tighter than `most`.
    private static func bend(from root: CGPoint, to paw: CGPoint) -> CGFloat {
        let bone: CGFloat = 3.7, most: CGFloat = 2.2
        let half = hypot(paw.x - root.x, paw.y - root.y) / 2
        return min(most, max(0, bone * bone - half * half).squareRoot())
    }

    /// The pose `t` of the way from one to another. What cannot be halfway
    /// changes in the middle: things around the cat fade out until then, and
    /// new ones fade in from there.
    static func mix(_ from: MenuBarCatPose, _ to: MenuBarCatPose, _ t: CGFloat) -> MenuBarCatPose {
        (t < 0.5 ? from : to).with { pose in
            for point in points { pose[keyPath: point] = .mix(from[keyPath: point], to[keyPath: point], t) }
            for amount in amounts { pose[keyPath: amount] = .mix(from[keyPath: amount], to[keyPath: amount], t) }
            for prop in pose.props.indices { pose.props[prop].opacity *= abs(1 - 2 * t) }
        }
    }

    /// The pose at `phase`, 0 to 1, of a movement that goes round through
    /// evenly spaced `keys`. A Catmull-Rom curve carries every joint through
    /// its keys without stopping at them.
    static func loop(_ keys: [MenuBarCatPose], at phase: CGFloat) -> MenuBarCatPose {
        let place = (phase - floor(phase)) * CGFloat(keys.count)
        let index = Int(place), t = place - CGFloat(index)
        let around = (-1...2).map { keys[(index + $0 + keys.count) % keys.count] }
        func curve(_ value: (MenuBarCatPose) -> CGFloat) -> CGFloat {
            let (a, b, c, d) = (value(around[0]), value(around[1]), value(around[2]), value(around[3]))
            return b + t / 2 * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
        }
        return around[1].with { pose in
            for point in points {
                pose[keyPath: point] = CGPoint(x: curve { $0[keyPath: point].x }, y: curve { $0[keyPath: point].y })
            }
            for amount in amounts { pose[keyPath: amount] = curve { $0[keyPath: amount] } }
        }
    }
}

extension CGFloat {
    static func mix(_ from: CGFloat, _ to: CGFloat, _ t: CGFloat) -> CGFloat { from + (to - from) * t }

    /// 0 to 1 with a gentle start and a gentle end.
    var eased: CGFloat { self * self * (3 - 2 * self) }
}

extension CGPoint {
    static func + (left: CGPoint, right: CGPoint) -> CGPoint { CGPoint(x: left.x + right.x, y: left.y + right.y) }

    static func mix(_ from: CGPoint, _ to: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: .mix(from.x, to.x, t), y: .mix(from.y, to.y, t))
    }
}

/// Poses shown one after the other at an even pace.
struct MenuBarCatClip {
    /// As many pictures a second as film has: enough for what a cat does in
    /// one place.
    static let filmRate: Double = 24

    let poses: [MenuBarCatPose]
    /// Poses a second. A gait's clip is one stride and lasts one second of
    /// its layer's time; the layer's speed makes it the stride's real length.
    let rate: Double

    var duration: TimeInterval { Double(poses.count) / rate }

    /// The pictures before a time, and those from then on.
    func split(at time: TimeInterval) -> (before: MenuBarCatClip, after: MenuBarCatClip) {
        let count = Int((time * rate).rounded(.up))
        return (MenuBarCatClip(poses: Array(poses.prefix(count)), rate: rate),
                MenuBarCatClip(poses: Array(poses.dropFirst(count)), rate: rate))
    }

    /// The same clip coming out of another movement. That one goes on
    /// meanwhile and has no say any more after `length`, so nothing jumps.
    /// - Parameter last: The other movement by the time since this clip began.
    func coming(outOf last: (TimeInterval) -> MenuBarCatPose, over length: TimeInterval) -> MenuBarCatClip {
        MenuBarCatClip(poses: poses.enumerated().map { index, pose in
            let time = Double(index) / rate
            return time < length ? .mix(last(time), pose, CGFloat(time / length).eased) : pose
        }, rate: rate)
    }
}

/// The strides of a cat, each leading back into its own start.
enum MenuBarCatStride {
    case walk, trot, gallop

    func clip(pictures: Int) -> MenuBarCatClip {
        clip(from: 0, to: 1, pictures: pictures)
    }

    /// The part of the run between two times, counted in strides.
    func clip(from start: TimeInterval, to end: TimeInterval, pictures: Int) -> MenuBarCatClip {
        let rate = Double(pictures) / (end - start)
        return MenuBarCatClip(poses: (0..<pictures).map { pose(at: CGFloat(start + Double($0) / rate)) }, rate: rate)
    }

    func pose(at phase: CGFloat) -> MenuBarCatPose {
        switch self {
        case .walk: return Self.walking.pose(at: phase)
        case .trot: return Self.trotting.pose(at: phase)
        case .gallop:
            return MenuBarCatPose.loop(Self.galloping, at: phase).with { pose in
                for leg in [\MenuBarCatPose.nearHind, \.farHind, \.nearFront, \.farFront] {
                    pose[keyPath: leg].paw.y = max(MenuBarCatPose.ground, pose[keyPath: leg].paw.y)
                }
            }.jointed()
        }
    }

    // MARK: Walk and trot

    /// Legs that take turns under a level back.
    private struct Beat {
        /// How far a paw travels ahead of and behind its shoulder or hip.
        let reach: CGFloat
        let lift: CGFloat
        /// The share of the stride a paw spends on the ground.
        let stance: CGFloat
        /// When in the stride each paw lands.
        let nearHind, farHind, nearFront, farFront: CGFloat
        let bounce: CGFloat
        let crouch: CGFloat
        /// 0 carries head and tail high, 1 stretches both out.
        let haste: CGFloat

        func pose(at phase: CGFloat) -> MenuBarCatPose {
            let turn = 2 * CGFloat.pi * phase
            // Up and down twice a stride, once for each pair of legs. Hip and
            // shoulder take it in turns, which is the roll of a walking cat.
            let rise = bounce * cos(2 * turn), roll = bounce * 0.5 * sin(2 * turn)
            let sway = sin(turn)
            return MenuBarCatPose().with { pose in
                pose.hip = CGPoint(x: 9, y: 8.4 - crouch + rise + roll)
                pose.chest = CGPoint(x: 18, y: 8.6 - crouch * 0.8 + rise - roll)
                pose.arch = 0.5
                pose.head = CGPoint(x: 22.9 + haste * 0.6, y: 12.5 - crouch * 1.2 + rise * 0.4)
                pose.tilt = -haste * 0.04
                pose.ears = haste * 0.4
                pose.nearHind.paw = paw(at: phase + nearHind, under: pose.hip.x - 0.3)
                pose.farHind.paw = paw(at: phase + farHind, under: pose.hip.x + 1)
                pose.nearFront.paw = paw(at: phase + nearFront, under: pose.chest.x + 0.6)
                pose.farFront.paw = paw(at: phase + farFront, under: pose.chest.x + 1.7)
                pose.tailMiddle = .mix(CGPoint(x: -2.4 - sway * 0.5, y: 10.6), CGPoint(x: -0.6, y: 11 + sway), haste)
                pose.tailTip = .mix(CGPoint(x: -1 + sway * 0.8, y: 17.6), CGPoint(x: -2.8, y: 13.4 - sway * 1.8), haste)
            }.jointed()
        }

        /// Slides back along the ground at the speed the cat moves, then
        /// swings forward through the air.
        private func paw(at phase: CGFloat, under rest: CGFloat) -> CGPoint {
            let phase = phase - floor(phase)
            let ground = MenuBarCatPose.ground
            if phase < stance { return CGPoint(x: rest + reach * (1 - 2 * phase / stance), y: ground) }
            let swing = (phase - stance) / (1 - stance)
            return CGPoint(x: rest - reach + 2 * reach * swing.eased, y: ground + lift * sin(.pi * swing))
        }
    }

    /// Four beats, each paw on its own.
    private static let walking = Beat(reach: 2.5, lift: 1.7, stance: 0.62, nearHind: 0, farHind: 0.5,
                                      nearFront: 0.25, farFront: 0.75, bounce: 0.25, crouch: 0, haste: 0)
    /// Two beats, diagonal pairs together.
    private static let trotting = Beat(reach: 3.7, lift: 2.6, stance: 0.46, nearHind: 0, farHind: 0.5,
                                       nearFront: 0.5, farFront: 0, bounce: 0.6, crouch: 0.4, haste: 0.6)

    // MARK: Gallop

    /// The gallop of a cat is not legs under a body but a spine that opens
    /// and closes. It is in the air twice a stride: gathered, with the hind
    /// paws reaching past the front ones, and stretched out flat. In between
    /// the hind legs throw the shoulders up and the front legs catch them,
    /// which lifts the rump. The keys follow the phases in Muybridge's
    /// photographs of a running cat.
    private static let galloping: [MenuBarCatPose] = [
        // In the air, gathered.
        key(hip: (10.6, 8.7), chest: (17.0, 8.0), arch: 1.9, head: (22.4, 11.2), tilt: -0.05,
            nearHind: (15.2, 3.4), farHind: (16.8, 4.2), nearFront: (12.4, 3.0), farFront: (11.4, 4.0),
            tail: (1.6, 13.2), tip: (-2.3, 14.2)),
        // The hind paws land under the chest.
        key(hip: (10.0, 7.5), chest: (17.6, 8.7), arch: 1.3, head: (22.9, 11.9), tilt: 0.03,
            nearHind: (14.2, 1.5), farHind: (15.9, 1.7), nearFront: (17.8, 4.0), farFront: (18.8, 5.0),
            tail: (0.9, 11.2), tip: (-2.5, 14.4)),
        // They push, and the shoulders rise.
        key(hip: (9.4, 7.5), chest: (18.4, 9.4), arch: 0.3, head: (23.8, 12.4), tilt: 0.07,
            nearHind: (9.6, 1.5), farHind: (11.3, 1.5), nearFront: (23.2, 5.6), farFront: (24.6, 6.8),
            tail: (0.2, 8.8), tip: (-2.7, 12.2)),
        // In the air, stretched out.
        key(hip: (8.8, 8.3), chest: (19.0, 8.7), arch: -0.4, head: (24.5, 11.7), tilt: 0.02,
            nearHind: (2.2, 3.9), farHind: (3.7, 3.0), nearFront: (25.6, 4.0), farFront: (27.0, 5.0),
            tail: (-0.2, 9.4), tip: (-2.9, 10.0)),
        // The front paws land, far one last.
        key(hip: (8.8, 9.0), chest: (18.8, 7.7), arch: 0, head: (24.3, 10.8), tilt: -0.07,
            nearHind: (3.8, 5.4), farHind: (5.2, 4.8), nearFront: (22.9, 1.5), farFront: (24.9, 2.0),
            tail: (-0.2, 11.6), tip: (-2.9, 8.8)),
        // They carry, and the rump rises.
        key(hip: (9.4, 9.6), chest: (18.2, 7.4), arch: 0.7, head: (23.6, 10.5), tilt: -0.09,
            nearHind: (8.0, 4.8), farHind: (9.4, 4.8), nearFront: (18.2, 1.5), farFront: (20.2, 1.5),
            tail: (0.4, 13.4), tip: (-2.8, 9.8)),
        // They push off, and the back closes over them.
        key(hip: (10.2, 9.4), chest: (17.4, 7.6), arch: 1.5, head: (22.8, 10.7), tilt: -0.08,
            nearHind: (12.4, 4.2), farHind: (13.8, 4.6), nearFront: (13.6, 1.6), farFront: (15.5, 1.5),
            tail: (1.2, 14.2), tip: (-2.5, 12.2)),
    ]

    /// Where in the gallop the cat flies stretched out: at its fourth key.
    static let stretched = 3 / CGFloat(galloping.count)

    private typealias Place = (x: CGFloat, y: CGFloat)

    private static func key(hip: Place, chest: Place, arch: CGFloat, head: Place, tilt: CGFloat,
                            nearHind: Place, farHind: Place, nearFront: Place, farFront: Place,
                            tail: Place, tip: Place) -> MenuBarCatPose {
        func point(_ place: Place) -> CGPoint { CGPoint(x: place.x, y: place.y) }
        return MenuBarCatPose().with { pose in
            pose.hip = point(hip)
            pose.chest = point(chest)
            pose.arch = arch
            pose.head = point(head)
            pose.tilt = tilt
            pose.ears = 1
            pose.nearHind.paw = point(nearHind)
            pose.farHind.paw = point(farHind)
            pose.nearFront.paw = point(nearFront)
            pose.farFront.paw = point(farFront)
            pose.tailMiddle = point(tail)
            pose.tailTip = point(tip)
        }
    }
}
