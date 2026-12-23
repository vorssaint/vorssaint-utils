// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import os
import QuartzCore
import SwiftUI

/// The app's own type; the renderer's branch below carries a copy that reads
/// isolated preferences.
private typealias Style = MenuBarMetricAppearance

private extension MenuBarCatDirector {
    /// A usage the cat takes at its word.
    mutating func scene(usage: Double, at now: TimeInterval, acts: Bool) -> Scene {
        scene(after: MenuBarCatReading(usage: usage), at: now, acts: acts)
    }
}

/// The menu bar cat: when it does what, how it is drawn and played, and
/// where it stands. Real buttons, views and layers in windows that are never
/// ordered onscreen; the CPU branch of the renderer comes from production.
enum MenuBarCatTests {
    enum MenuBarMetric { case cpu, cpuTemperature }
    struct SystemSnapshot {
        var cpuUsage: Double?
        var cpuUsageReadAt: TimeInterval? = 7
        var cpuTemperature: Double?
    }
    static var defaults: UserDefaults!
    enum Renderer {
        typealias MenuBarSegment = MenuBarCatTests.MenuBarSegment
        typealias MenuBarBlockStyle = MenuBarCatTests.MenuBarBlockStyle
        typealias SystemSnapshot = MenuBarCatTests.SystemSnapshot
        typealias MenuBarMetric = MenuBarCatTests.MenuBarMetric
        typealias MemoryPressure = MenuBarCatTests.MemoryPressure
        typealias MenuBarMetricAppearance = MenuBarCatTests.MenuBarMetricAppearance
        static var defaults: UserDefaults! { MenuBarCatTests.defaults }
    }

    static func run(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.menu-bar-cat"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        self.defaults = defaults
        defer {
            defaults.removePersistentDomain(forName: domain)
            self.defaults = nil
        }
        gaits(suite)
        schedule(suite)
        momentum(suite)
        pouncing(suite)
        drawing(suite)
        preferences(suite, defaults)
        segments(suite, defaults)
        MainActor.assumeIsolated {
            playing(suite)
            acting(suite)
            transitions(suite)
            effort(suite)
            appearance(suite)
            placing(suite)
        }
    }

    // MARK: - When

    private static func gaits(_ suite: TestSuite) {
        func gait(after readings: [Double]) -> MenuBarCatGait {
            readings.reduce(.rest) { .gait(for: $1, from: $0) }
        }
        suite.expect(gait(after: [0.04, 0.10, 0.05, 0.10, 0.04]) == .rest,
                     "the readings of an idle Mac never make the cat get up")
        suite.expect(gait(after: [0.17]) == .rest && gait(after: [0.18]) == .walk
                     && gait(after: [0.18, 0.13]) == .walk && gait(after: [0.18, 0.11]) == .rest,
                     "the cat gets up above the boundary and sits down below it, not in between")
        suite.expect(gait(after: [1]) == .gallop && gait(after: [1, 0]) == .rest
                     && gait(after: [1, 0.5]) == .trot && gait(after: [0.2, 0.5]) == .trot,
                     "a jump in usage goes straight to the matching gait")
        for boundary in [MenuBarCatGait.walk, .trot, .gallop] {
            let low = boundary.start - 0.01, high = boundary.start + 0.01
            let settled = gait(after: [high, low, high, low])
            suite.expect(gait(after: [high, low, high, low, high]) == settled,
                         "usage hovering at the start of \(boundary) does not flip the gait")
        }
        // How often the legs are seen to swing, read off the pictures: a paw
        // that is at its lowest twice a stride, near or far, beats twice.
        var current = MenuBarCatGait.rest, paces: [Double] = []
        for usage in stride(from: 0.2, through: 1, by: 0.05) {
            current = .gait(for: usage, from: current)
            guard let poses = current.clip?.poses else { suite.expect(false, "the cat moves at \(usage)"); continue }
            // The hind paws far apart, the other one ahead each time, or together.
            let leads = poses.map { $0.nearHind.paw.x > $0.farHind.paw.x + 2 }
            let alternates = leads.contains(true) && poses.contains { $0.farHind.paw.x > $0.nearHind.paw.x + 2 }
            paces.append((alternates ? 2 : 1) / current.strideDuration(for: usage))
        }
        suite.expect(zip(paces, paces.dropFirst()).allSatisfy { $0 < $1 }, "more usage always looks faster, whatever the gait (\(paces))")
        suite.expect((paces.last ?? 0) >= 2 * (paces.first ?? .infinity), "a busy Mac looks much faster than a calm one")
        suite.expectClose(MenuBarCatGait.cadence(for: .nan), MenuBarCatGait.cadence(for: 0), "a reading that is no number is no usage")
        for gait in MenuBarCatGait.allCases {
            guard let clip = gait.clip else { continue }
            suite.expect(gait.fastestRate <= 60, "\(gait) shows no more pictures than a 60 Hz display can")
            let end = MenuBarCatGait.allCases.first { $0 > gait }.map { $0.start + MenuBarCatGait.margin } ?? 1
            let rates = stride(from: gait.start - MenuBarCatGait.margin, through: end, by: 0.005)
                .map { clip.rate / gait.strideDuration(for: $0) }
            suite.expect(rates.allSatisfy { $0 <= gait.fastestRate + 0.001 },
                         "\(gait) never shows more pictures a second than it asks the display for")
        }
    }

    /// What the cat did, one reading every `interval` seconds.
    private static func acts(every interval: Double, for length: Double, extraCalls: Bool = false, allowed: Bool = true,
                             usage: (Double) -> Double = { _ in 0.05 }) -> [(act: MenuBarCatAct, since: Double)] {
        var director = MenuBarCatDirector(), found: [(act: MenuBarCatAct, since: Double)] = []
        for time in stride(from: 0.0, through: length, by: interval) {
            for _ in 0..<(extraCalls ? 4 : 1) {
                let scene = director.scene(usage: usage(time), at: time, acts: allowed)
                if case let .acting(act, since) = scene, found.last?.since != since { found.append((act, since)) }
            }
        }
        return found
    }

    private static func schedule(_ suite: TestSuite) {
        let games = MenuBarCatAct.games
        let day: [MenuBarCatAct] = games.flatMap { [.swish, .blink, .glance, $0, .groom] } + [.doze]
        for interval in [1.0, 2, 5] {
            let quiet = acts(every: interval, for: 900), did = Array(quiet.map(\.act).dropFirst())
            suite.expect(quiet.first?.act == .groom && (quiet.first?.since ?? .infinity) <= max(interval, 2), "a cat with nothing to do washes at once")
            suite.expect((quiet.first { games.contains($0.act) }?.since ?? .infinity) <= 30 + interval,
                         "and plays within half a minute, give or take a reading (every \(interval) s)")
            suite.expect(Array(did.prefix(day.count)) == day,
                         "a quiet cat notices, plays, washes, and sleeps when it has played enough (every \(interval) s: \(did.prefix(day.count)))")
            let nap = did.dropFirst(day.count).prefix { $0 == .snore }
            suite.expect(nap.count > 1 && Array(did.dropFirst(day.count + nap.count).prefix(2 + day.count)) == [.stretch, .groom] + day,
                         "it sleeps, stretches, washes and starts over (every \(interval) s)")
            let again = acts(every: interval, for: 900)
            suite.expect(again.map(\.act) == quiet.map(\.act) && again.map(\.since) == quiet.map(\.since), "nothing it does is left to chance")
            let moving = quiet.map(\.act.duration).reduce(0, +) / 900
            // Enough to catch it at something, and as much time to rest.
            suite.expect((0.4...0.6).contains(moving), "the cat moves for \(Int(moving * 100)) % of a quiet spell")
        }
        let once = acts(every: 1, for: 900), often = acts(every: 1, for: 900, extraCalls: true)
        suite.expect(once.map(\.since) == often.map(\.since) && once.map(\.act) == often.map(\.act),
                     "asking more often does not make the cat act more often")
        suite.expect(acts(every: 1, for: 900, allowed: false).isEmpty, "a cat that may not play only rests")
        // Up again every six seconds, which is in the middle of washing.
        let washes = acts(every: 1, for: 300) { $0.truncatingRemainder(dividingBy: 6) == 0 ? 0.9 : 0.05 }
            .filter { $0.act == .groom }.map(\.since)
        suite.expect(washes.count > 1 && zip(washes, washes.dropFirst()).allSatisfy { $1 - $0 >= MenuBarCatDirector.clean },
                     "a cat that is disturbed does not wash again each time it sits (\(washes))")

        let afterWalk = acts(every: 1, for: 200) { $0 < 10 ? 0.2 : 0.05 }.map(\.act)
        suite.expect(Array(afterWalk.prefix(6)) == [.settle, .groom, .swish, .blink, .glance, games[0]],
                     "after a short walk the cat sits down and is ready to play (\(afterWalk.prefix(6)))")
        let afterGallop = acts(every: 1, for: 200) { $0 < 120 ? 1 : 0.05 }.map(\.act)
        suite.expect(Array(afterGallop.prefix(4)) == [.settle, .groom, .doze, .snore],
                     "after a long gallop it sits down, washes and sleeps (\(afterGallop.prefix(4)))")

        var director = MenuBarCatDirector()
        let sleepy = MenuBarCatDirector.stamina
        suite.expect(director.scene(usage: 0, at: 0, acts: false) == .sitting
                     && director.scene(usage: 0, at: sleepy, acts: false) == .sleeping
                     && director.scene(usage: 0, at: sleepy + 1, acts: false) == .sleeping, "a long quiet spell ends asleep")
        let running = director.scene(usage: 0.5, at: sleepy + 2, acts: true)
        guard case let .running(gait, strideDuration, takeoff) = running else {
            return suite.expect(false, "work wakes the cat at once")
        }
        suite.expect(gait == .trot && strideDuration == gait.strideDuration(for: 0.5), "work wakes the cat at once")
        suite.expect(takeoff == MenuBarCatTakeoff(style: .pounce, gait: .trot, strideDuration: strideDuration, since: sleepy + 2),
                     "a jump of the CPU makes it pounce")
        suite.expect(director.scene(usage: 0, at: sleepy + 3, acts: true) == .acting(.settle, since: sleepy + 3),
                     "after work the cat sits down")
    }

    private static func momentum(_ suite: TestSuite) {
        /// How the cat runs after each reading; nil when it does not.
        func runs(_ readings: [(usage: Double, readAt: TimeInterval?)], every interval: TimeInterval = 1)
            -> [(gait: MenuBarCatGait, strideDuration: TimeInterval)?] {
            var director = MenuBarCatDirector()
            return readings.enumerated().map { index, reading in
                let reading = MenuBarCatReading(usage: reading.usage, readAt: reading.readAt)
                guard case let .running(gait, strideDuration, _) =
                        director.scene(after: reading, at: Double(index) * interval, acts: true) else { return nil }
                return (gait, strideDuration)
            }
        }
        func gaits(_ readings: [(usage: Double, readAt: TimeInterval?)]) -> [MenuBarCatGait?] { runs(readings).map { $0?.gait } }

        suite.expect(gaits([(0.05, 0), (0.9, 1), (0.05, 2), (0.9, 3), (0.2, 4), (0.9, 5)])
                     == [nil, .gallop, .gallop, .gallop, .gallop, .gallop], "a running cat runs on over a short lull")
        suite.expect(gaits([(0.05, 0), (0.9, 1), (0.05, 2), (0.05, 3), (0.9, 4)]) == [nil, .gallop, .gallop, nil, .gallop],
                     "it stops when the lull lasts, and starts at once")
        suite.expect(gaits([(0.9, 1), (0.05, 2), (0.05, 2), (0.05, 2)]) == [.gallop, .gallop, .gallop, .gallop],
                     "the same reading again does not make a lull last, however much later")
        suite.expect(gaits([(0.9, 1), (0.05, 2), (0.05, 2.85)]) == [.gallop, .gallop, nil],
                     "the next reading does, however soon it comes")
        suite.expect(gaits([(0.9, nil), (0.05, nil)]) == [.gallop, nil], "a usage nobody measured is taken at its word")
        for before in [0.9, 0.52] {
            let strides = runs([(0.9, 1), (before, 2), (0.05, 3), (0.05, 3)]).map { $0?.strideDuration ?? 0 }
            suite.expect(strides[2] > strides[0] && strides[2] >= strides[1] && strides[3] == strides[2],
                         "a lull never makes it faster, and it slows down right away (\(strides))")
        }
    }

    private static func pouncing(_ suite: TestSuite) {
        /// How the cat takes off at each reading, one a second.
        func takeoffs(_ readings: [Double], acts: Bool = true) -> [MenuBarCatTakeoff.Style?] {
            var director = MenuBarCatDirector()
            return readings.enumerated().map { time, usage in
                guard case let .running(_, _, takeoff?) = director.scene(usage: usage, at: Double(time), acts: acts),
                      takeoff.since == Double(time) else { return nil }
                return takeoff.style
            }
        }
        suite.expect(takeoffs([0.05, 0.5]) == [nil, .pounce] && takeoffs([0.05, 0.2, 0.9]) == [nil, .rise, .pounce],
                     "the cat pounces when the CPU jumps")
        suite.expect(takeoffs([0.05, 0.2, 0.5, 0.9, 0.5, 0.2, 0.05]) == [nil, .rise, nil, nil, nil, nil, nil],
                     "it gets up once and changes its pace with the CPU")
        suite.expect(takeoffs([0.05, 0.9, 0.95, 0.9]) == [nil, .pounce, nil, nil], "it pounces once a jump")
        suite.expect(takeoffs([0.9, 0.9]) == [nil, nil], "the first reading is no jump")
        suite.expect(takeoffs([0.05, 0.9], acts: false) == [nil, .rise], "a cat that may not play just gets up and runs")
        // A load that comes and goes every second.
        let flicker = takeoffs((0..<60).map { $0.isMultiple(of: 2) ? 0.05 : 0.9 }), pause = Int(MenuBarCatDirector.birds)
        suite.expect(flicker.filter { $0 == .pounce }.count <= 60 / pause && flicker.contains(.rise),
                     "after a pounce the cat only gets up for a while")
        // Back in the gait it pounced into, but the pounce is over.
        var director = MenuBarCatDirector()
        let returning = [0.05, 0.5, 0.2, 0.5].enumerated().map { director.scene(usage: $1, at: Double($0) * 0.5, acts: true) }
        guard case .running(.trot, _, nil) = returning[3] else { return suite.expect(false, "a pounce does not come back with its gait") }

        for gait in MenuBarCatGait.allCases where gait != .rest {
            for usage in stride(from: gait.start, through: 1, by: 0.05) {
                let rise = MenuBarCatTakeoff(style: .rise, gait: gait, strideDuration: gait.strideDuration(for: usage), since: 0)
                suite.expect(rise.clip(from: .sitting).poses.count == Int((rise.duration * MenuBarCatClip.filmRate).rounded(.up)),
                             "getting up into a \(gait) at \(usage) has as many pictures as film")
            }
        }
        for (gait, usage) in [(MenuBarCatGait.trot, 0.4), (.gallop, 0.75), (.gallop, 1)] {
            let strideDuration = gait.strideDuration(for: usage)
            let pounce = MenuBarCatTakeoff(style: .pounce, gait: gait, strideDuration: strideDuration, since: 0)
            let clip = pounce.clip(from: .sleeping), stride = gait.clip!.poses
            suite.expectClose(clip.duration, pounce.duration, "the pictures of a pounce fill its time")
            suite.expect(clip.poses[0].with { $0.props = [] } == .sleeping, "it starts from the pose the cat is in")
            // One picture before the end the cat is where the stride's last picture has it, give or take a picture.
            func far(_ a: MenuBarCatPose, _ b: MenuBarCatPose) -> CGFloat { hypot(a.nearHind.paw.x - b.nearHind.paw.x, a.nearHind.paw.y - b.nearHind.paw.y) }
            let step = zip(stride, stride.dropFirst() + [stride[0]]).map(far).max()!
            suite.expect(far(clip.poses[clip.poses.count - 1], stride[0]) <= step, "a pounce at \(usage) leads into the run")
        }
    }

    // MARK: - Looks

    private static let white = ColorValue(red: 1, green: 1, blue: 1)

    private static func pixels(_ image: CGImage?) -> [UInt8] {
        guard let image, let data = image.dataProvider?.data as Data? else { return [] }
        return [UInt8](data)
    }

    private static func difference(_ left: [UInt8], _ right: [UInt8]) -> Int {
        guard left.count == right.count else { return .max }
        return zip(left, right).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
    }

    /// Whether the cat, without its props, stays inside its place. Drawn with
    /// room around it to see what would be cut off.
    private static func fits(_ pose: MenuBarCatPose, drawnBy artist: MenuBarCatArtist) -> Bool {
        let room = 4, scale = 2, place = MenuBarCatArtist.canvas
        let width = (Int(place.width) + 2 * room) * scale, height = (Int(place.height) + 2 * room) * scale
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        context.translateBy(x: CGFloat(room), y: CGFloat(room))
        artist.draw(pose.with { $0.props = [] }, in: context)
        let bytes = pixels(context.makeImage()), edge = room * scale
        return !(0..<height).contains { y in
            (0..<width).contains { x in
                (x < edge || y < edge || x >= width - edge || y >= height - edge) && bytes[(y * width + x) * 4 + 3] > 127
            }
        }
    }

    private static func drawing(_ suite: TestSuite) {
        let plain = MenuBarCatArtist(look: MenuBarCatLook(), ink: white)
        for gait in MenuBarCatGait.allCases {
            guard let clip = gait.clip else { continue }
            let frames = clip.poses.map { pixels(plain.image(of: $0, scale: 2)) }
            let steps = zip(frames, frames.dropFirst()).map(difference)
            suite.expect(steps.allSatisfy { $0 > 0 }, "every picture of \(gait) moves the cat")
            suite.expect(difference(frames[frames.count - 1], frames[0]) <= steps.max() ?? 0,
                         "\(gait) runs back into its first picture without a jump")
        }
        let gallop = MenuBarCatGait.gallop.clip?.poses ?? []
        suite.expect(gallop.contains { min($0.nearHind.paw.x, $0.farHind.paw.x) > max($0.nearFront.paw.x, $0.farFront.paw.x) }
                     && gallop.contains { $0.nearFront.paw.x - $0.nearHind.paw.x > 20 },
                     "a gallop crosses the legs under the body and stretches them out")
        suite.expect(gallop.filter { pose in
            [pose.nearHind, pose.farHind, pose.nearFront, pose.farFront].allSatisfy { $0.paw.y > MenuBarCatPose.ground + 0.5 }
        }.count >= 2, "a gallop leaves the ground")
        let movements = MenuBarCatGait.allCases.compactMap { gait in gait.clip.map { ("\(gait)", $0.poses) } }
            + MenuBarCatAct.allCases.map { ("\($0)", $0.clip.poses) }
            + [("pounce", MenuBarCatTakeoff(style: .pounce, gait: .gallop, strideDuration: 0.25, since: 0).clip(from: .sitting).poses)]
        for (name, poses) in movements {
            let cut = MenuBarCatType.allCases.filter { type in
                let artist = MenuBarCatArtist(look: MenuBarCatLook(type: type), ink: white)
                return poses.contains { !fits($0, drawnBy: artist) }
            }
            suite.expect(cut.isEmpty, "no part of the cat is cut off in \(name): \(cut)")
        }
        for act in MenuBarCatAct.allCases {
            let start: MenuBarCatPose
            switch act {
            case .settle: start = MenuBarCatStride.walk.pose(at: 0)
            case .snore, .stretch: start = .sleeping
            case .doze, .groom, .swish, .blink, .glance, .hunt, .chaseTail, .pushCup, .roll: start = .sitting
            }
            let poses = act.clip.poses, rest: MenuBarCatPose = act == .snore || act == .doze ? .sleeping : .sitting
            suite.expect(pixels(plain.image(of: poses[0], scale: 2)) == pixels(plain.image(of: start, scale: 2)),
                         "\(act) starts from the pose the cat is in")
            suite.expect(pixels(plain.image(of: poses[poses.count - 1], scale: 2)) == pixels(plain.image(of: rest, scale: 2))
                         && act.restingPose == rest, "\(act) ends in the pose the cat stays in")
        }
        for color in [false, true] {
            let sitting = MenuBarCatType.allCases.map { type in
                pixels(MenuBarCatArtist(look: MenuBarCatLook(type: type, usesOwnColor: color), ink: white)
                    .image(of: .sitting, scale: 2))
            }
            suite.expect(Set(sitting).count == MenuBarCatType.allCases.count,
                         "every type looks different \(color ? "in its own color" : "in one color")")
        }
        let size = plain.image(of: .sitting, scale: 2).map { CGSize(width: $0.width, height: $0.height) }
        suite.expect(size == CGSize(width: 2 * MenuBarCatArtist.canvas.width, height: 2 * MenuBarCatArtist.canvas.height),
                     "a picture has the pixels of its place on a Retina display")
        // Premultiplied, so a color without red has none anywhere.
        let blue = pixels(MenuBarCatArtist(look: MenuBarCatLook(usesOwnColor: true, colorHex: "#0000FF"), ink: white)
            .image(of: .sitting, scale: 2))
        suite.expect(stride(from: 0, to: blue.count, by: 4).allSatisfy { blue[$0] == 0 } && blue.contains(255),
                     "a color of its own replaces the menu bar's")
    }

    // MARK: - Settings

    private static func preferences(_ suite: TestSuite, _ defaults: UserDefaults) {
        let registered = Defaults.registeredDefaults
        suite.expect(registered[DefaultsKey.menuBarCatType] as? String == MenuBarCatType.standard.rawValue
                     && registered[DefaultsKey.menuBarCatUsesCustomColor] as? Bool == false
                     && registered[DefaultsKey.menuBarCatColor] as? String == MenuBarCatLook.defaultColorHex
                     && registered[DefaultsKey.menuBarCatShowsPercentage] as? Bool == true,
                     "the cat starts in the menu bar's color with the percentage beside it")
        suite.expect(ColorValue.storedHex(MenuBarCatLook.defaultColorHex, fallback: "") == MenuBarCatLook.defaultColorHex,
                     "the first color offered is one a setting can hold")
        suite.expect(MenuBarCatLook.stored(in: defaults) == MenuBarCatLook(), "without settings the look is the standard one")
        defaults.set("siamese", forKey: DefaultsKey.menuBarCatType)
        defaults.set("#0000FF", forKey: DefaultsKey.menuBarCatColor)
        suite.expect(MenuBarCatLook.stored(in: defaults) == MenuBarCatLook(type: .siamese),
                     "a saved color waits until it is asked for")
        defaults.set(true, forKey: DefaultsKey.menuBarCatUsesCustomColor)
        suite.expect(MenuBarCatLook.stored(in: defaults).color == ColorValue(red: 0, green: 0, blue: 1),
                     "the saved color is used once it is on")
        defaults.set("lion", forKey: DefaultsKey.menuBarCatType)
        defaults.set("bad", forKey: DefaultsKey.menuBarCatColor)
        suite.expect(Style.offered(withCPU: true) == [.values, .bars, .cat] && Style.offered(withCPU: false) == [.values, .bars]
                     && Style.cat.shown(withCPU: true) == .cat && Style.cat.shown(withCPU: false) == .values
                     && Style.bars.shown(withCPU: false) == .bars, "without the CPU reading there is no cat to choose or set up")
        suite.expect(MenuBarCatLook.stored(in: defaults) == MenuBarCatLook(usesOwnColor: true),
                     "values it does not know fall back to the standard cat and color")

        for (style, before, after) in [(Style.values, false, false), (.bars, false, false), (.cat, false, true),
                                       (.values, true, true), (.cat, true, true)] {
            defaults.set(before, forKey: DefaultsKey.menuBarCPU)
            style.choose(in: defaults)
            suite.expect(Style.stored(in: defaults) == style && defaults.bool(forKey: DefaultsKey.menuBarCPU) == after,
                         "choosing \(style) with the CPU reading \(before ? "on" : "off") leaves it \(after ? "on" : "off")")
        }
        defaults.set("banana", forKey: DefaultsKey.menuBarMetricAppearance)
        suite.expect(Style.stored(in: defaults) == .values, "unknown menu bar appearances fall back to numeric values")
        suite.expect(Style.cat.allowsCombinedTemperatures, "a cat may have usage and temperature in one block beside it")
    }

    private static func segments(_ suite: TestSuite, _ defaults: UserDefaults) {
        func content(_ appearance: String, percentage: Bool = true, combined: Bool = true,
                     metrics: [MenuBarMetric] = [.cpu, .cpuTemperature],
                     usage: Double? = 0.42, temperature: Double? = 55) -> [String] {
            defaults.set(appearance, forKey: DefaultsKey.menuBarMetricAppearance)
            defaults.set(percentage, forKey: DefaultsKey.menuBarCatShowsPercentage)
            defaults.set(combined, forKey: DefaultsKey.menuBarCombineTemperatures)
            let snapshot = SystemSnapshot(cpuUsage: usage, cpuTemperature: temperature)
            return Renderer.blockSegments(for: snapshot, metrics: metrics, style: .dense).compactMap {
                switch $0 {
                case let .cat(reading): return "cat \(reading.usage)\(reading.readAt == 7 ? "" : " read at no time")"
                case let .metricBlock(label, value, _, _, _, _): return "\(label) \(value)"
                case let .usageBarBlock(label, fraction, _, _): return "\(label) bar \(fraction ?? -1)"
                default: return nil
                }
            }
        }
        suite.expect(content("cat", metrics: [.cpu]) == ["cat 0.42", "CPU 42%"], "the cat runs ahead of the CPU number")
        suite.expect(content("cat", percentage: false, metrics: [.cpu]) == ["cat 0.42"], "without the percentage the cat is alone")
        suite.expect(content("cat") == ["cat 0.42", "CPU 42% 55°"], "usage and temperature share the block beside the cat")
        suite.expect(content("cat", percentage: false) == ["cat 0.42", "CPU°C 55°"],
                     "hiding the percentage keeps the temperature: \(content("cat", percentage: false))")
        suite.expect(content("cat", percentage: false, combined: false) == ["cat 0.42", "CPU°C 55°"]
                     && content("cat", combined: false) == ["cat 0.42", "CPU 42%", "CPU°C 55°"],
                     "separate temperatures stay separate")
        suite.expect(content("cat", metrics: [.cpuTemperature]) == ["CPU°C 55°"], "no CPU reading, no cat")
        suite.expect(content("cat", metrics: [.cpu], usage: nil).isEmpty, "the cat waits for the first CPU sample")
        for percentage in [true, false] {
            suite.expect(content("values", percentage: percentage) == ["CPU 42% 55°"]
                         && content("bars", percentage: percentage) == ["CPU bar 0.42", "CPU°C 55°"],
                         "the cat's percentage setting leaves the other styles alone")
        }
    }

    // MARK: - Playing

    private final class Window: NSWindow {
        var shown = true
        var exposed = true
        override var isVisible: Bool { shown }
        override var occlusionState: NSWindow.OcclusionState { exposed ? [.visible] : [] }
        func notifyVisibility() {
            NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self)
        }
    }

    private static func window(_ appearance: NSAppearance.Name = .darkAqua) -> Window {
        let window = Window(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40), styleMask: .borderless,
                            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = NSView(frame: CGRect(x: 0, y: 0, width: 200, height: 40))
        return window
    }

    @MainActor private final class Stage {
        let window = MenuBarCatTests.window()
        let view = MenuBarCatView(frame: CGRect(origin: .zero, size: MenuBarCatArtist.canvas))
        /// Moved by hand from here on. Core Animation drops what is over by
        /// its own clock, so the test plays an hour ahead of it, however
        /// long it takes.
        var time = CACurrentMediaTime() + 3600
        var liveliness = MenuBarCatView.Liveliness(moves: true, plays: true)

        /// Whether each picture was drawn on the main thread.
        private let drawn = OSAllocatedUnfairLock(initialState: [Bool]())
        var threads: [Bool] { drawn.withLock { $0 } }

        init() {
            view.player.now = { [unowned self] in time }
            view.player.draw = { [drawn, draw = view.player.draw] pose, artist, scale in
                drawn.withLock { $0.append(Thread.isMainThread) }
                return draw(pose, artist, scale)
            }
            view.liveliness = { [unowned self] in liveliness }
            window.contentView?.addSubview(view)
        }

        func show(_ usage: Double, readAt: TimeInterval? = nil) {
            view.show(MenuBarCatReading(usage: usage, readAt: readAt), look: MenuBarCatLook())
        }

        /// Until everything asked for so far is drawn and handed over.
        func deliver() {
            repeat { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001)) } while view.player.isDrawing
        }

        var animation: CAKeyframeAnimation? { view.player.figure.animation(forKey: "cat") as? CAKeyframeAnimation }
        /// What the person sees at the stage's time.
        var visible: [UInt8] {
            for key in ["transition", "cat"] {
                guard let animation = view.player.figure.animation(forKey: key) as? CAKeyframeAnimation,
                      let pictures = animation.values as? [CGImage] else { continue }
                let place = (view.player.localTime - animation.beginTime) / animation.duration
                guard place >= 0, place < 1 || animation.repeatCount == .infinity else { continue }
                return pixels(pictures[Int((place - floor(place)) * Double(pictures.count))])
            }
            return picture
        }
        var picture: [UInt8] { pixels(view.player.figure.contents.map { $0 as! CGImage }) }
    }

    @MainActor private static func playing(_ suite: TestSuite) {
        let stage = Stage(), view = stage.view
        stage.show(0.05)
        suite.expect(stage.animation == nil && !stage.picture.isEmpty, "a resting cat is one still picture")
        suite.expect(view.hitTest(.zero) == nil && !view.isAccessibilityElement(),
                     "the cat takes no clicks and is no element of its own for VoiceOver")
        stage.show(0.2)
        stage.deliver()
        guard let walk = stage.animation else { return suite.expect(false, "the cat walks") }
        suite.expect(walk.calculationMode == .discrete && walk.repeatCount == .infinity
                     && walk.values?.count == MenuBarCatGait.walk.clip?.poses.count,
                     "a stride repeats as whole pictures")
        suite.expect(walk.preferredFrameRateRange.preferred == Float(MenuBarCatGait.walk.fastestRate)
                     && walk.preferredFrameRateRange.maximum == Float(2 * MenuBarCatGait.walk.fastestRate),
                     "the animation asks for the rate its fastest stride needs")
        suite.expectClose(Double(view.player.figure.speed), 1 / MenuBarCatGait.walk.strideDuration(for: 0.2),
                          "the layer's time passes in strides")

        let before = view.player.localTime
        stage.show(0.3)
        suite.expect(stage.animation === walk || stage.animation?.beginTime == walk.beginTime, "a change of speed keeps the walk going")
        suite.expectClose(view.player.localTime, before, "the cat speeds up from where it is")
        stage.time += 0.1
        suite.expectClose(view.player.localTime - before, 0.1 / MenuBarCatGait.walk.strideDuration(for: 0.3),
                          "from then on it goes at the new speed")
        stage.show(0.5)
        stage.show(0.9)
        stage.deliver()
        let gallop = stage.animation
        suite.expect(gallop?.values?.count == MenuBarCatGait.gallop.clip?.poses.count, "high usage changes the gait")
        suite.expectClose(gallop?.beginTime ?? 0.5, (gallop?.beginTime ?? 0).rounded(), "the new gait is alone from a whole stride on")

        let running = stage.picture
        for (hide, name) in [({ stage.window.exposed = $0; stage.window.notifyVisibility() }, "covered"),
                             ({ view.isHidden = !$0 }, "hidden"),
                             ({ $0 ? stage.window.contentView?.addSubview(view) : view.removeFromSuperview() }, "removed")]
            as [((Bool) -> Void, String)] {
            hide(false)
            suite.expect(stage.animation == nil && stage.picture == running, "a \(name) cat keeps its picture and stops running")
            stage.show(0.9)
            suite.expect(stage.animation == nil, "a reading does not start a \(name) cat")
            hide(true)
            stage.deliver()
            suite.expect(stage.animation != nil, "a \(name) cat runs on when it is back")
        }

        stage.liveliness.moves = false
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        suite.expect(stage.animation == nil, "turning on Reduce Motion stops a running cat without a new reading")
        stage.liveliness.moves = true
        stage.liveliness.plays = false
        stage.show(0.9)
        stage.deliver()
        suite.expect(stage.animation != nil, "saving power does not stop the cat from running")
        stage.liveliness.moves = false
        stage.show(0.9)
        suite.expect(stage.animation == nil && stage.picture == running, "Reduce Motion leaves a still running cat")
        stage.show(0)
        suite.expect(stage.animation == nil && stage.picture != running, "and a still sitting one")
    }

    @MainActor private static func acting(_ suite: TestSuite) {
        let stage = Stage()
        stage.show(0)
        let sitting = stage.picture
        stage.time += MenuBarCatDirector.rest.upperBound
        stage.show(0)
        guard case let .acting(act, since) = stage.view.scene else {
            return suite.expect(false, "a cat left alone does something")
        }
        suite.expect(stage.animation == nil && stage.picture == sitting, "the main thread does not wait for the pictures")
        stage.deliver()
        suite.expect(!stage.threads.isEmpty && !stage.threads.contains(true), "the act is drawn away from the main thread")
        suite.expect(stage.animation?.values?.count == act.clip.poses.count && stage.animation?.repeatCount == 0
                     && stage.view.player.figure.speed == 1, "\(act) plays once at its own pace")
        suite.expectClose(stage.animation?.beginTime ?? 0, since, "the act counts from when it was due")
        stage.time += act.duration + 0.1
        stage.show(0)
        suite.expect(stage.animation == nil && stage.view.scene == .sitting && stage.picture == sitting,
                     "after the act the cat sits still")

        // Work that starts while an act is being drawn wins.
        stage.time += MenuBarCatDirector.rest.upperBound
        stage.show(0)
        stage.show(0.9)
        let gallop = MenuBarCatGait.gallop.clip?.poses.count
        stage.deliver()
        suite.expect(stage.animation?.values?.count == gallop, "an act that is no longer wanted never plays")

        // A jump from rest: pounce and run are handed over together.
        let hunter = Stage()
        hunter.show(0)
        let waiting = hunter.picture, jump = hunter.time
        hunter.show(0.9)
        suite.expect(hunter.animation == nil && hunter.picture == waiting, "the cat keeps its pose until the pounce is drawn")
        hunter.deliver()
        let pounce = hunter.view.player.figure.animation(forKey: "transition"), run = hunter.animation
        suite.expect(pounce != nil && run?.repeatCount == .infinity, "the run is there before the pounce is over")
        if let pounce, let run {
            suite.expectClose(run.beginTime, pounce.beginTime + pounce.duration, "the run takes over when the pounce ends")
            suite.expectClose(run.beginTime, run.beginTime.rounded(), "on a whole stride")
            suite.expectClose(pounce.duration / Double(hunter.view.player.figure.speed),
                              MenuBarCatTakeoff(style: .pounce, gait: .gallop, strideDuration: MenuBarCatGait.gallop.strideDuration(for: 0.9), since: jump).duration,
                              "the pounce takes its time however fast the layer's time passes")
        }
        hunter.show(0.05)
        hunter.deliver()
        suite.expect(hunter.view.player.figure.animation(forKey: "transition")?.duration == MenuBarCatAct.stopping.duration
                     && hunter.animation?.duration == MenuBarCatAct.sittingDown.duration, "a cat that stops does not finish its pounce")

        // Sitting down never changes, so only the way to a stop is drawn anew.
        let restless = Stage()
        let drawn = [0.9, 0.05, 0.9, 0.05].map { usage in
            let before = restless.threads.count
            restless.time += 3
            restless.show(usage)
            restless.deliver()
            return restless.threads.count - before
        }
        suite.expect(drawn[1] > drawn[3] && drawn[3] == MenuBarCatAct.stopping.poses.count,
                     "the pictures of sitting down are drawn once (\(drawn))")

        let tired = Stage()
        tired.window.exposed = false
        for second in 0...Int(MenuBarCatDirector.stamina) { tired.time += second > 0 ? 1 : 0; tired.show(0) }
        suite.expect(tired.view.scene == .sleeping && tired.animation == nil, "a cat nobody sees falls asleep without a show")
    }

    /// Whatever the cat does next starts from what is on screen.
    @MainActor private static func transitions(_ suite: TestSuite) {
        func change(_ stage: Stage, to usage: Double, _ name: String) {
            let before = stage.visible
            stage.show(usage)
            suite.expect(stage.visible == before, "\(name): the cat goes on until the pictures are there")
            stage.deliver()
            suite.expect(stage.visible == before, "\(name): nothing jumps")
        }
        for (first, second) in [(0.2, 0.4), (0.4, 0.9), (0.9, 0.4), (0.4, 0.2), (0.9, 0.05), (0.2, 0.05)] {
            for wait in [0.1, 0.33, 3.21] {
                let stage = Stage()
                stage.show(first)
                stage.deliver()
                suite.expect(stage.visible == stage.picture, "a cat that comes into view sets off from its still picture")
                stage.time += wait
                change(stage, to: second, "\(first) to \(second) after \(wait) s")
                // And again before that is over.
                stage.time += 0.15
                change(stage, to: first, "\(first) to \(second) and back after \(wait) s")
            }
        }
        // The CPU gets busy once in the middle of everything the cat does alone.
        let interruptions = [(0.3, 0.2), (0.5, 0.9), (0.7, 0.4)]
        for round in interruptions.indices {
            let stage = Stage()
            stage.show(0.05)
            var left = Set(MenuBarCatAct.allCases)
            for _ in 0..<900 where !left.isEmpty {
                stage.time += 1
                stage.show(0.05)
                guard case let .acting(act, since) = stage.view.scene, left.remove(act) != nil else { continue }
                stage.deliver()
                let (part, usage) = interruptions[(left.count + round) % interruptions.count]
                stage.time = max(stage.time, since + act.duration * part)
                change(stage, to: usage, "\(act) at \(part) to \(usage)")
            }
            suite.expect(left.isEmpty, "every act was interrupted, but not \(left)")
        }
    }

    /// Most of the work the cat makes is drawing its pictures. A quiet cat
    /// that plays about needs 13 to 15 a second, and the worst load that was
    /// found 17. A picture takes 0.17 to 0.24 ms on a Mac with Apple silicon,
    /// so 18 a second are at most 0.45 % of a core.
    @MainActor private static func effort(_ suite: TestSuite) {
        let limit = 18.0, length = 120
        let picture = MenuBarCatArtist(look: MenuBarCatLook(), ink: white).image(of: .sitting, scale: 1)
        let count = OSAllocatedUnfairLock(initialState: 0)
        func effort(_ load: [Double]) -> Double {
            let stage = Stage()
            stage.view.player.draw = { _, _, _ in count.withLock { $0 += 1 }; return picture }
            count.withLock { $0 = 0 }
            for second in 0..<length {
                stage.time += 1
                stage.show(load[second % load.count], readAt: stage.time)
                if stage.view.player.isDrawing { stage.deliver() }
            }
            return Double(count.withLock { $0 }) / Double(length)
        }
        // One reading a second, the most the monitor takes. The worst loads
        // of a search through short patterns, those of two levels up to a
        // minute, and random ones of up to eleven readings.
        var loads: [[Double]] = [[0.05], [0.9, 0.4, 0.2], [0.9, 0.05, 0.2, 0.9, 0.4, 0.2, 0.4],
                                 [0.2, 0.2, 0.9, 0.2, 0.2, 0.4, 0.4, 0.9, 0.4, 0.2, 0.4]]
        for (busy, calm) in [(0.9, 0.2), (0.9, 0.05), (0.4, 0.2), (0.4, 0.05), (0.2, 0.05)] {
            for length in [1, 2, 3, 4, 6, 12, 20] { loads.append([busy] + Array(repeating: calm, count: length)) }
        }
        let worst = loads.map { (load: $0, effort: effort($0)) }.max { $0.effort < $1.effort }!
        suite.expect(worst.effort <= limit, "none of the worst loads known has more than \(limit) pictures drawn a second: \(worst)")
    }

    @MainActor private static func appearance(_ suite: TestSuite) {
        func brightest(_ pixels: [UInt8]) -> UInt8 {
            stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] }.max() ?? 0
        }
        let stage = Stage()
        stage.show(0)
        suite.expect(brightest(stage.picture) > 200, "on a dark menu bar the cat is light")
        stage.window.appearance = NSAppearance(named: .aqua)
        suite.expect(brightest(stage.picture) < 60, "on a light menu bar it turns dark by itself")

        // AppKit pictures the item for another display's menu bar.
        func brightestStride() -> UInt8 { (stage.animation?.values as? [CGImage])?.map { brightest(pixels($0)) }.max() ?? 0 }
        stage.show(0.2)
        stage.deliver()
        stage.time += 2
        let run = stage.animation, phase = stage.view.player.localTime
        stage.window.appearance = NSAppearance(named: .darkAqua)
        let lent = stage.picture
        stage.window.appearance = NSAppearance(named: .aqua)
        stage.deliver()
        suite.expect(brightest(lent) > 200 && brightest(stage.picture) < 60, "the still cat follows an appearance it is lent")
        suite.expect(run != nil && stage.animation === run && stage.view.player.localTime == phase, "the run does not notice")
        stage.window.appearance = NSAppearance(named: .darkAqua)
        stage.deliver()
        suite.expect(brightestStride() > 200, "the run follows an appearance that stays")

        let light = window(.aqua)
        let host = NSHostingView(rootView: MenuBarCatSample(reading: MenuBarCatReading(usage: 0), look: MenuBarCatLook()))
        light.contentView?.addSubview(host)
        host.frame = CGRect(x: 0, y: 0, width: 60, height: 40)
        host.layoutSubtreeIfNeeded()
        func find(_ view: NSView) -> MenuBarCatView? {
            view as? MenuBarCatView ?? view.subviews.lazy.compactMap(find).first
        }
        let sample = find(host)
        suite.expect(brightest(pixels(sample?.player.figure.contents.map { $0 as! CGImage })) > 200,
                     "the black cards of Settings show a light cat on a light Mac too")
        for (second, usage) in [0.9, 0.05].enumerated() {
            host.rootView = MenuBarCatSample(reading: MenuBarCatReading(usage: usage, readAt: Double(second)), look: MenuBarCatLook())
            host.layoutSubtreeIfNeeded()
        }
        guard case .running(.gallop, _, _) = sample?.scene else {
            return suite.expect(false, "the cat of the preview in Settings runs on over a short lull too")
        }
    }

    // MARK: - Where

    private static func block(width: CGFloat) -> NSAttributedString {
        let attachment = NSTextAttachment()
        attachment.image = NSImage(size: NSSize(width: width, height: 20), flipped: false) { rect in
            NSColor.black.setFill()
            rect.fill()
            return true
        }
        attachment.bounds = NSRect(x: 0, y: -5.7, width: width, height: 20)
        return NSAttributedString(attachment: attachment)
    }

    private static func title(_ prefix: String, cat: Bool = true) -> NSAttributedString {
        let title = NSMutableAttributedString(string: prefix)
        if cat { title.append(MenuBarCatPlaceholder.attachment()) }
        title.append(block(width: 24))
        title.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: 11.6, weight: .medium),
                           range: NSRange(location: 0, length: title.length))
        return title
    }

    private static func button(_ title: NSAttributedString, glyph: CGFloat?, height: CGFloat = 24) -> NSButton {
        let button = NSButton(frame: .zero)
        button.isBordered = false
        button.alignment = .left
        button.imagePosition = glyph == nil ? .noImage : .imageLeading
        button.image = glyph.map { NSImage(size: NSSize(width: $0, height: 16)) }
        button.attributedTitle = title
        button.setFrameSize(NSSize(width: ceil(button.intrinsicContentSize.width) + 4, height: height))
        return button
    }

    /// Where the button really draws the black block behind the cat's place.
    private static func blockEdge(in button: NSButton) -> CGFloat? {
        guard let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds) else { return nil }
        button.cacheDisplay(in: button.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / button.bounds.width
        return (0..<bitmap.pixelsWide).first { x in
            (bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 2)?.alphaComponent ?? 0) > 0.9
        }.map { CGFloat($0) / scale }
    }

    @MainActor private static func placing(_ suite: TestSuite) {
        let window = window(), host = MenuBarCatHost()
        func add(_ button: NSButton) -> NSButton { window.contentView?.addSubview(button); return button }
        func update(_ buttons: NSButton..., reading: MenuBarCatReading = MenuBarCatReading(usage: 0)) {
            host.update(buttons: buttons, reading: reading, look: MenuBarCatLook())
        }
        func check(_ button: NSButton, _ situation: String) {
            guard let view = host.view, view.superview === button, let edge = blockEdge(in: button) else {
                return suite.expect(false, "the cat is on its button \(situation)")
            }
            suite.expect(abs(view.frame.maxX - edge) <= 1 && view.frame.size == MenuBarCatArtist.canvas
                         && abs(view.frame.midY - button.bounds.midY) <= 0.5,
                         "the cat fills its place \(situation): \(view.frame), next reading at \(edge)")
        }

        let main = add(button(title(" "), glyph: 18))
        update(main)
        check(main, "beside the glyph")
        let cat = host.view
        main.image = NSImage(size: NSSize(width: 34, height: 16))
        main.setFrameSize(NSSize(width: main.frame.width + 16, height: 24))
        update(main)
        check(main, "beside a wider glyph")
        main.image = NSImage(size: NSSize(width: 18, height: 16))
        main.attributedTitle = title(" 1:20  ")
        main.setFrameSize(NSSize(width: ceil(main.intrinsicContentSize.width) + 4, height: 24))
        update(main)
        check(main, "after a countdown")
        main.setFrameSize(NSSize(width: main.frame.width, height: 37))
        check(main, "in a taller menu bar, without being told")
        suite.expect(host.view === cat, "it stays the same cat throughout")

        let separate = add(button(title(""), glyph: nil))
        main.attributedTitle = NSAttributedString(string: "")
        update(main, separate)
        check(separate, "on an item of its own")
        suite.expect(!main.subviews.contains { $0 is MenuBarCatView }, "it leaves the button it was on")

        let plain = add(button(title(" ", cat: false), glyph: 18))
        suite.expect(blockEdge(in: plain) != nil && MenuBarCatPlaceholder.range(in: plain.attributedTitle) == nil,
                     "a title without the cat keeps no place for it")
        update(plain)
        suite.expect(host.view == nil && separate.subviews.allSatisfy { !($0 is MenuBarCatView) },
                     "without a place there is no cat left behind")

        let clicked = add(button(title(" "), glyph: 18))
        let ranges = [NSRange(location: 1, length: 2)]
        let bare = MenuBarTitleGeometry.spans(of: ranges, in: clicked)
        update(clicked)
        suite.expect(bare == MenuBarTitleGeometry.spans(of: ranges, in: clicked) && bare[0] != nil,
                     "the cat does not move what a click on a reading finds")
        update(clicked, reading: MenuBarCatReading(usage: 0.9, readAt: 1))
        update(clicked, reading: MenuBarCatReading(usage: 0, readAt: 2))
        guard case .running(.gallop, _, _) = host.view?.scene else {
            return suite.expect(false, "the cat of the menu bar runs on over a short lull")
        }
        let center = clicked.superview?.convert(NSPoint(x: host.view?.frame.midX ?? 0, y: clicked.bounds.midY), from: clicked)
        suite.expect(center.flatMap { window.contentView?.hitTest($0) } === clicked, "a click on the cat reaches the button")
        suite.expect(MenuBarTitleGeometry.spans(of: [NSRange(location: 90, length: 1)], in: clicked) == [nil],
                     "a range the title does not have has no place")
        suite.expect(MenuBarSpacingSupport.metricTitleMatches(title(" ").attributedSubstring(from: NSRange(location: 0, length: 2)),
                                                              current: title(" ").attributedSubstring(from: NSRange(location: 0, length: 2))),
                     "the cat's place alone never makes the title be written again")
    }
}
