// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import QuartzCore

/// Plays what the director decides on a layer of small pictures. They are
/// drawn once, away from the main thread, and handed to Core Animation. From
/// then on the cat moves without waking the app, which only sets how fast
/// time passes on the layer.
///
/// Every movement sets off from what is on screen, and what is on screen
/// goes on until the pictures of the next movement are there.
@MainActor
final class MenuBarCatPlayer {
    typealias Scene = MenuBarCatDirector.Scene

    private enum Playback: Equatable {
        case nothing
        case stride(MenuBarCatGait)
        case act(MenuBarCatAct, since: TimeInterval)
    }

    /// A clip on the layer's time line, which counts seconds for an act and
    /// strides for a run.
    private struct Reel {
        let clip: MenuBarCatClip
        let begin, length: TimeInterval
        /// Pictures a second at the most.
        let rate: Double
        /// The gait whose stride this is, over and over again.
        var gait: MenuBarCatGait?

        func pose(at time: TimeInterval) -> MenuBarCatPose? {
            let place = (time - begin) / length
            guard place >= 0, gait != nil || place < 1 else { return nil }
            return clip.poses[Int((place - floor(place)) * Double(clip.poses.count))]
        }
    }

    /// The layer's own time at a moment, and how much of it passes a second.
    private struct Clock {
        let time, moment: TimeInterval
        let pace: Double
    }

    /// What is played next: reels in the order they come. Without a clock of
    /// its own the layer's time goes on as it is.
    private struct Programme {
        let reels: [Reel]
        var clock: Clock?
    }

    /// Where a time line in strides begins. Not at 0, which Core Animation
    /// takes for now.
    private static let firstStride: TimeInterval = 1

    static let animationKey = "cat"
    /// What plays ahead of the stride when the cat sets off or changes gait.
    static let takeoffKey = "takeoff"

    /// The layer whose time is the cat's time.
    let figure = CALayer()
    /// The clock layers run on. Tests bring their own.
    var now: () -> TimeInterval = CACurrentMediaTime

    private var scene = Scene.sitting
    /// Nil when what plays has to be drawn again.
    private var playback: Playback?
    private var reels: [Reel] = []
    private var drawing: Task<Void, Never>?

    private var artist: MenuBarCatArtist?
    /// The strides this artist has drawn.
    private var strides: [MenuBarCatGait: [CGImage]] = [:]
    private var stillPose: MenuBarCatPose?
    /// The still pose by every artist who was asked for it.
    private var stills: [MenuBarCatArtist: CGImage] = [:]

    deinit { drawing?.cancel() }

    /// Whether the cat still goes on with what it did before.
    var isDrawing: Bool { drawing != nil }

    /// Brings the layer in line with a scene, touching only what changed.
    /// - Parameter moves: False leaves a still picture and lets go of all
    ///   others.
    func show(_ scene: Scene, by artist: MenuBarCatArtist, scale: CGFloat, moves: Bool) {
        self.scene = scene
        Self.withoutActions {
            if artist != self.artist || scale != figure.contentsScale {
                self.artist = artist
                figure.contentsScale = scale
                stills = [:]
                strides = [:]
                playback = nil
            }
            let wanted = moves ? self.wanted : .nothing
            if wanted != playback {
                playback = wanted
                start(wanted, by: artist)
            }
            if !moves { strides = [:] }
            guard !isDrawing else { return }
            hold(scene.stillPose, by: artist)
            matchPace()
        }
    }

    /// Shows the still pose as another artist draws it, and leaves what
    /// plays as it is.
    func showStill(by artist: MenuBarCatArtist) {
        guard let stillPose, let still = stills[artist] ?? artist.image(of: stillPose, scale: figure.contentsScale) else { return }
        stills[artist] = still
        Self.withoutActions { figure.contents = still }
    }

    /// Puts a pose under the animation, to show whenever none plays.
    private func hold(_ pose: MenuBarCatPose, by artist: MenuBarCatArtist) {
        if pose != stillPose {
            stillPose = pose
            stills = [:]
        }
        showStill(by: artist)
    }

    static func withoutActions(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: - What comes next

    private var wanted: Playback {
        switch scene {
        case let .running(gait, _, _): return .stride(gait)
        case let .acting(act, since): return now() < since + act.duration ? .act(act, since: since) : .nothing
        case .sitting, .sleeping: return .nothing
        }
    }

    private func programme(for playback: Playback) -> Programme? {
        switch playback {
        case .nothing: return nil
        case let .act(act, since): return programme(for: act, since: since)
        case let .stride(gait):
            if case let .running(_, _, takeoff?) = scene, takeoff.gait == gait, now() < takeoff.end {
                return programme(for: takeoff)
            }
            return programme(for: gait)
        }
    }

    private func programme(for act: MenuBarCatAct, since: TimeInterval) -> Programme {
        var clip = act.clip
        if act == .settle, isRunning {
            let stride = localTime
            clip = MenuBarCatAct.settling(outOf: { pose(at: stride + $0) }, at: Double(figure.speed))
        }
        return Programme(reels: [Reel(clip: clip, begin: since, length: clip.duration, rate: clip.rate)],
                         clock: Clock(time: since, moment: since, pace: 1))
    }

    /// The takeoff counts in seconds and the layer in strides. It is over on
    /// a whole stride, where the run takes over.
    private func programme(for takeoff: MenuBarCatTakeoff) -> Programme {
        let clip = takeoff.clip(from: pose(at: localTime))
        let length = clip.duration / takeoff.strideDuration, end = Self.firstStride + length.rounded(.up)
        return Programme(reels: [Reel(clip: clip, begin: end - length, length: length, rate: clip.rate)]
                             + run(takeoff.gait, from: end),
                         clock: Clock(time: end - length, moment: takeoff.since, pace: 1 / takeoff.strideDuration))
    }

    /// One gait turns into the other up to a whole stride, where the new one
    /// is left alone, and for half a stride at least. A cat that was not
    /// running yet begins its first stride, which is its still picture.
    private func programme(for gait: MenuBarCatGait) -> Programme {
        let start = localTime, end = (start + 0.5).rounded(.up)
        guard isRunning, let clip = gait.clip(from: start, to: end, outOf: pose) else {
            return Programme(reels: run(gait, from: Self.firstStride),
                             clock: pace.map { Clock(time: Self.firstStride, moment: now(), pace: $0) })
        }
        return Programme(reels: [Reel(clip: clip, begin: start, length: end - start, rate: gait.fastestRate)]
            + run(gait, from: end))
    }

    private func run(_ gait: MenuBarCatGait, from stride: TimeInterval) -> [Reel] {
        gait.clip.map { [Reel(clip: $0, begin: stride, length: $0.duration, rate: gait.fastestRate, gait: gait)] } ?? []
    }

    // MARK: - Drawing and playing

    /// Has the pictures drawn and plays them, unless something else is
    /// started in the meantime.
    private func start(_ playback: Playback, by artist: MenuBarCatArtist) {
        drawing?.cancel()
        drawing = nil
        guard let programme = programme(for: playback) else { return clear() }
        let scale = figure.contentsScale, known = strides
        // The cat answers to the CPU, and most of all when that is busy.
        drawing = Task(priority: .userInitiated) { [weak self] in
            let pictures = await Self.pictures(for: programme.reels, by: artist, scale: scale, known: known)
            guard let self, !Task.isCancelled else { return }
            drawing = nil
            Self.withoutActions {
                self.clear()
                self.hold(self.scene.stillPose, by: artist)
                self.play(programme, pictures)
            }
        }
    }

    /// A long act is over a hundred pictures. The main thread has events to
    /// answer in the time they take.
    private nonisolated static func pictures(for reels: [Reel], by artist: MenuBarCatArtist, scale: CGFloat,
                                             known: [MenuBarCatGait: [CGImage]]) async -> [[CGImage]] {
        reels.map { reel in reel.gait.flatMap { known[$0] } ?? artist.images(of: reel.clip, scale: scale) }
    }

    private func play(_ programme: Programme, _ pictures: [[CGImage]]) {
        if let clock = programme.clock { set(clock) } else { matchPace() }
        reels = programme.reels
        for (reel, pictures) in zip(reels, pictures) {
            let animation = CAKeyframeAnimation(keyPath: "contents")
            animation.values = pictures
            animation.calculationMode = .discrete
            animation.beginTime = reel.begin
            animation.duration = reel.length
            animation.repeatCount = reel.gait == nil ? 0 : .infinity
            // Asks to be looked at no more often than needed. Every display
            // has a whole fraction of its refresh rate between a rate and
            // its double.
            let rate = Float(reel.rate)
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: 2 * rate, preferred: rate)
            let isAhead = reel.gait == nil && reels.count > 1
            figure.add(animation, forKey: isAhead ? Self.takeoffKey : Self.animationKey)
            if let gait = reel.gait { strides[gait] = pictures }
        }
    }

    private func clear() {
        figure.removeAnimation(forKey: Self.animationKey)
        figure.removeAnimation(forKey: Self.takeoffKey)
        reels = []
    }

    // MARK: - What is on screen

    private var isRunning: Bool { reels.last?.gait != nil }

    /// The pose the cat has, or will have if it goes on like this, at a time
    /// of the layer.
    private func pose(at time: TimeInterval) -> MenuBarCatPose {
        reels.lazy.compactMap { $0.pose(at: time) }.first ?? stillPose ?? .sitting
    }

    /// The layer's own time.
    var localTime: TimeInterval {
        let parentTime = figure.superlayer?.convertTime(now(), from: nil) ?? now()
        return (parentTime - figure.beginTime) * Double(figure.speed) + figure.timeOffset
    }

    /// Has the layer's time pass as fast as the cat is to run from here on.
    /// The time it shows stays, so the cat speeds up without skipping a step.
    private func matchPace() {
        guard let pace, figure.speed != Float(pace) else { return }
        set(Clock(time: localTime, moment: now(), pace: pace))
    }

    /// Strides a second, for a cat that is to run.
    private var pace: Double? {
        guard case let .running(_, strideDuration, _) = scene else { return nil }
        return 1 / strideDuration
    }

    private func set(_ clock: Clock) {
        figure.timeOffset = clock.time
        figure.beginTime = figure.superlayer?.convertTime(clock.moment, from: nil) ?? clock.moment
        figure.speed = Float(clock.pace)
    }
}

private extension MenuBarCatArtist {
    /// Poses that repeat, such as a held look, share one picture. Stops when
    /// nobody waits for them any more.
    func images(of clip: MenuBarCatClip, scale: CGFloat) -> [CGImage] {
        var images: [CGImage] = []
        var last: MenuBarCatPose?
        for pose in clip.poses where !Task.isCancelled {
            if pose == last, let image = images.last { images.append(image); continue }
            guard let image = image(of: pose, scale: scale) else { continue }
            images.append(image)
            last = pose
        }
        return images
    }
}
