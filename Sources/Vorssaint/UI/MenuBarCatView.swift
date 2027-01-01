// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The menu bar cat. It passes CPU readings to its director and tells its
/// player who draws, how sharp, and whether anybody is there to see it.
/// `NotchDecorativeClock` steps smooth motion from the app, because a smooth
/// animation changes on every refresh of the display. The cat holds each
/// picture until the next is due, so Core Animation can have all of it.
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

    var liveliness: () -> Liveliness = { .current }
    let player = MenuBarCatPlayer()

    private let exposure = ExposureObserver()
    private var director = MenuBarCatDirector()
    private(set) var scene = MenuBarCatDirector.Scene.sitting
    private var look = MenuBarCatLook()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(player.figure)
        setAccessibilityElement(false)
        // A cat that runs in Settings has no next reading to wait for.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(play), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { MenuBarCatArtist.canvas }

    /// Clicks belong to the reading underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Tells the cat about a CPU reading. Acts that are due start here.
    func show(_ reading: MenuBarCatReading, look: MenuBarCatLook) {
        self.look = look
        scene = director.scene(after: reading, at: player.now(), acts: isExposed && liveliness().plays)
        play()
    }

    /// Out of sight the cat keeps a still picture, so it is there the moment
    /// it is uncovered.
    @objc private func play() {
        player.show(scene, by: artist, scale: drawingScale, moves: isExposed && liveliness().moves)
    }

    /// The artist for how things are now.
    private var artist: MenuBarCatArtist {
        // The menu bar's own color depends on the wallpaper behind it.
        var ink = ColorValue(red: 1, green: 1, blue: 1)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ink = ColorValue(.labelColor) ?? ink
        }
        return MenuBarCatArtist(look: look, ink: ink)
    }

    // MARK: - Changes around the cat

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        exposure.follow(window) { [weak self] in self?.play() }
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
        player.showStill(by: artist)
        DispatchQueue.main.async { [weak self] in self?.play() }
    }

    override func layout() {
        super.layout()
        MenuBarCatPlayer.withoutActions {
            player.figure.bounds = CGRect(origin: .zero, size: MenuBarCatArtist.canvas)
            player.figure.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
}

/// The cat on the black cards that stand for the menu bar in Settings.
struct MenuBarCatSample: NSViewRepresentable {
    let reading: MenuBarCatReading
    let look: MenuBarCatLook

    func makeNSView(context: Context) -> MenuBarCatView {
        let view = MenuBarCatView()
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: MenuBarCatView, context: Context) { view.show(reading, look: look) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MenuBarCatView, context: Context) -> CGSize? {
        MenuBarCatArtist.canvas
    }
}
