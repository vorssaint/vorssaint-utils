// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuartzCore
import SwiftUI

/// The menu bar cat, played by Core Animation from a handful of small
/// pictures. The app draws a stride once and hands it over; from then on the
/// cat runs without waking the app, which only sets how fast time passes on
/// its layer. `NotchDecorativeClock` steps smooth motion from the app instead,
/// because a smooth animation changes on every refresh of the display. This
/// one holds each picture until the next is due.
class MenuBarCatView: NSView {
    /// What the person and the Mac allow at the moment.
    struct Liveliness {
        /// Off for Reduce Motion: the cat takes a pose and keeps it.
        var moves: Bool
        /// Off to save power too: it still runs, which says something about
        /// the CPU, but does not play.
        var plays: Bool

        static var current: Liveliness {
            let moves = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            return Liveliness(moves: moves, plays: moves && !ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
    }

    private enum Playback: Equatable {
        case nothing
        case stride(MenuBarCatGait)
        case act(MenuBarCatAct, since: TimeInterval)
    }

    private static let animationKey = "cat"
    /// What plays ahead of the stride when the cat pounces.
    private static let pounceKey = "pounce"
    /// An act or a pounce is up to seventy pictures, 10 to 20 ms of drawing.
    /// The main thread has events to answer in that time.
    private static let easel = DispatchQueue(label: "com.vorssaint.menu-bar-cat", qos: .utility)

    /// Injected by tests; the clock is the one layers run on.
    var now: () -> TimeInterval = CACurrentMediaTime
    var liveliness: () -> Liveliness = { .current }

    /// The layer whose time is the cat's time.
    let figure = CALayer()
    private var director = MenuBarCatDirector()
    private(set) var scene = MenuBarCatDirector.Scene.sitting
    private var look = MenuBarCatLook()
    private var playback = Playback.nothing
    /// Counts what was started, so pictures drawn for something that is over
    /// by now are not played.
    private var starts = 0
    /// Until the pictures of what was started are there, the cat keeps the
    /// pose it has.
    private var isDrawing = false

    /// The strides belong to one artist, so to one look, ink and scale.
    private var artist: MenuBarCatArtist?
    private var strides: [MenuBarCatGait: [CGImage]] = [:]
    private var stillPose: MenuBarCatPose?
    /// The still pose by every artist who was asked for it.
    private var stills: [MenuBarCatArtist: CGImage] = [:]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(figure)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { MenuBarCatArtist.canvas }

    /// Clicks belong to the reading underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Tells the cat about a CPU reading. Acts that are due start here.
    func show(usage: Double, look: MenuBarCatLook) {
        self.look = look
        scene = director.scene(usage: usage, at: now(), acts: isExposed && liveliness().plays)
        play()
    }

    // MARK: - Changes around the cat

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            center.addObserver(self, selector: #selector(play),
                               name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        play()
    }

    override func viewDidHide() { super.viewDidHide(); play() }
    override func viewDidUnhide() { super.viewDidUnhide(); play() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); play() }

    /// With a second display AppKit does this several times a second: it
    /// lends the status item another appearance, takes a picture for the
    /// other menu bar and changes it back. The picture has to be right, so
    /// the still cat follows at once. What plays only follows if the change
    /// is still there afterwards.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        guard artist != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        showStill(by: newArtist())
        CATransaction.commit()
        DispatchQueue.main.async { [weak self] in self?.play() }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        figure.bounds = CGRect(origin: .zero, size: MenuBarCatArtist.canvas)
        figure.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    // MARK: - Playing

    private var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    private func newArtist() -> MenuBarCatArtist {
        // The menu bar's own color depends on the wallpaper behind it.
        var ink = ColorValue(red: 1, green: 1, blue: 1)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ink = ColorValue(.labelColor) ?? ink
        }
        return MenuBarCatArtist(look: look, ink: ink)
    }

    /// The artist for how things are now. A new one starts over.
    private func currentArtist() -> MenuBarCatArtist {
        let artist = newArtist()
        if artist == self.artist, figure.contentsScale == scale { return artist }
        self.artist = artist
        figure.contentsScale = scale
        stills = [:]
        strides = [:]
        playback = .nothing
        stopAnimations()
        return artist
    }

    /// Brings the layer in line with the scene, touching only what changed.
    /// Out of sight it keeps the still picture, so the cat is there the moment
    /// it is uncovered, and lets go of everything else.
    @objc private func play() {
        let artist = currentArtist()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let wanted = wantedPlayback()
        if wanted != playback {
            playback = wanted
            start(wanted, by: artist)
        }
        if !isExposed { strides = [:] }
        guard !isDrawing else { return }
        hold(scene.stillPose, by: artist)
        if case .stride = wanted, case let .running(_, strideDuration, _) = scene { setPace(1 / strideDuration) }
    }

    /// Puts a pose under the animation, to show whenever none plays.
    private func hold(_ pose: MenuBarCatPose, by artist: MenuBarCatArtist) {
        if pose != stillPose {
            stillPose = pose
            stills = [:]
        }
        showStill(by: artist)
    }

    private func showStill(by artist: MenuBarCatArtist) {
        guard let stillPose, let still = stills[artist] ?? artist.image(of: stillPose, scale: scale) else { return }
        stills[artist] = still
        figure.contents = still
    }

    private func wantedPlayback() -> Playback {
        guard isExposed, liveliness().moves else { return .nothing }
        switch scene {
        case let .running(gait, _, _): return .stride(gait)
        case let .acting(act, since): return now() < since + act.duration ? .act(act, since: since) : .nothing
        case .sitting, .sleeping: return .nothing
        }
    }

    private func stopAnimations() {
        figure.removeAnimation(forKey: Self.animationKey)
        figure.removeAnimation(forKey: Self.pounceKey)
        starts += 1
        isDrawing = false
    }

    private func start(_ playback: Playback, by artist: MenuBarCatArtist) {
        stopAnimations()
        switch playback {
        case .nothing: break
        case let .stride(gait):
            guard case let .running(_, _, pounce?) = scene, pounce.gait == gait, now() < pounce.end else {
                // From a whole stride of the layer's time, so a new gait
                // starts with the paws where the last one had them.
                return run(gait, from: floor(localTime), by: artist)
            }
            let clip = pounce.clip(from: stillPose ?? .sitting)
            draw(clip, by: artist) { view, pictures in
                // The pounce counts in seconds and the layer in strides. It
                // is over on a whole stride, where the run takes over.
                let length = clip.duration / pounce.strideDuration
                let start = 1 + length.rounded(.up) - length
                view.setTime(start, at: pounce.since, pace: 1 / pounce.strideDuration)
                let animation = Self.animation(of: pictures, lasting: length, rate: clip.rate)
                animation.beginTime = start
                view.figure.add(animation, forKey: Self.pounceKey)
                view.run(gait, from: start + length, by: artist)
            }
        case let .act(act, since):
            draw(act.clip, by: artist) { view, pictures in
                view.setTime(since, at: since, pace: 1)
                let animation = Self.animation(of: pictures, lasting: act.clip.duration, rate: act.clip.rate)
                animation.beginTime = since
                view.figure.add(animation, forKey: Self.animationKey)
            }
        }
    }

    private func run(_ gait: MenuBarCatGait, from stride: TimeInterval, by artist: MenuBarCatArtist) {
        guard let clip = gait.clip else { return }
        let pictures = strides[gait] ?? artist.images(of: clip, scale: scale)
        strides[gait] = pictures
        let animation = Self.animation(of: pictures, lasting: clip.duration, rate: gait.fastestRate)
        animation.repeatCount = .infinity
        animation.beginTime = stride
        figure.add(animation, forKey: Self.animationKey)
    }

    /// Draws a clip away from the main thread and presents it, unless
    /// something else was started in the meantime.
    private func draw(_ clip: MenuBarCatClip, by artist: MenuBarCatArtist,
                      then present: @escaping (MenuBarCatView, [CGImage]) -> Void) {
        isDrawing = true
        let start = starts, scale = scale
        Self.easel.async { [weak self] in
            let pictures = artist.images(of: clip, scale: scale)
            DispatchQueue.main.async {
                guard let self, start == self.starts else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.isDrawing = false
                self.hold(self.scene.stillPose, by: artist)
                present(self, pictures)
                CATransaction.commit()
            }
        }
    }

    private static func animation(of pictures: [CGImage], lasting duration: TimeInterval,
                                  rate: Double) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = pictures
        animation.calculationMode = .discrete
        animation.duration = duration
        // Asks to be looked at no more often than needed. Every display has a
        // whole fraction of its refresh rate between a rate and its double.
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: Float(rate), maximum: Float(2 * rate),
                                                             preferred: Float(rate))
        return animation
    }

    // MARK: - Time

    private var parentTime: TimeInterval { figure.superlayer?.convertTime(now(), from: nil) ?? now() }

    /// The layer's own time, in strides while the cat runs.
    var localTime: TimeInterval { (parentTime - figure.beginTime) * Double(figure.speed) + figure.timeOffset }

    /// Changes how fast the layer's time passes from here on. The time it
    /// shows stays, so the cat speeds up without skipping a step.
    private func setPace(_ strides: Double) {
        guard figure.speed != Float(strides) else { return }
        setTime(localTime, at: now(), pace: strides)
    }

    /// Lets the layer show a time of its own at a moment, and go on from there.
    private func setTime(_ time: TimeInterval, at moment: TimeInterval, pace: Double) {
        figure.timeOffset = time
        figure.beginTime = figure.superlayer?.convertTime(moment, from: nil) ?? moment
        figure.speed = Float(pace)
    }
}

private extension MenuBarCatArtist {
    /// Poses that repeat, such as a held look, share one picture.
    func images(of clip: MenuBarCatClip, scale: CGFloat) -> [CGImage] {
        var images: [CGImage] = []
        var last: MenuBarCatPose?
        for pose in clip.poses {
            if pose == last, let image = images.last { images.append(image); continue }
            guard let image = image(of: pose, scale: scale) else { continue }
            images.append(image)
            last = pose
        }
        return images
    }
}

/// The cat on the black cards that stand for the menu bar in Settings.
struct MenuBarCatSample: NSViewRepresentable {
    let usage: Double
    let look: MenuBarCatLook

    func makeNSView(context: Context) -> MenuBarCatView {
        let view = MenuBarCatView()
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: MenuBarCatView, context: Context) { view.show(usage: usage, look: look) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MenuBarCatView, context: Context) -> CGSize? {
        MenuBarCatArtist.canvas
    }
}
