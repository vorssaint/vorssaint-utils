// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Decorative motion is stepped on the bars' own layers at a limited rate,
/// without a SwiftUI timeline or repeated Canvas drawing in the app process.
struct NotchEqualizerBars: View {
    var isPlaying = true
    var bars = 4
    var barWidth: CGFloat = 2.5
    var height: CGFloat = 14
    var tint: Color = .white
    var live: [Double]? = nil
    var settlesAfter: TimeInterval? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = max(1, bars)
        NotchEqualizerBridge(animates: isPlaying && !reduceMotion, bars: count,
                             barWidth: barWidth, height: height, tint: NSColor(tint),
                             levels: isPlaying && !reduceMotion ? live : nil,
                             settlesAfter: settlesAfter)
            .frame(width: CGFloat(count) * barWidth + CGFloat(count - 1) * barWidth * 0.85,
                   height: height)
            // A hosted view has no baseline of its own, so beside text it
            // would hang below the line and make the row taller. The bars
            // stand on the baseline like the glyphs next to them.
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            .alignmentGuide(.lastTextBaseline) { $0[.bottom] }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

private struct NotchEqualizerBridge: NSViewRepresentable {
    let animates: Bool
    let bars: Int
    let barWidth: CGFloat
    let height: CGFloat
    let tint: NSColor
    let levels: [Double]?
    let settlesAfter: TimeInterval?

    func makeNSView(context: Context) -> NotchEqualizerView { NotchEqualizerView() }

    func updateNSView(_ view: NotchEqualizerView, context: Context) {
        view.configure(animates: animates, bars: bars, barWidth: barWidth, height: height,
                       tint: tint, levels: levels, settlesAfter: settlesAfter)
    }

    static func dismantleNSView(_ view: NotchEqualizerView, coordinator: ()) { view.stop() }
}

final class NotchEqualizerView: NSView {
    private var bars: [CALayer] = []
    private var barWidth: CGFloat = 0
    private var height: CGFloat = 0
    private var animates = false
    private var levels: [Double]?
    private var settlesAfter: TimeInterval?
    private var settled = false
    private var settleOrigin: CFTimeInterval = 0
    private var currentTint: CGColor?
    private var visibilityObservers: [NSObjectProtocol] = []
    /// Each bar's swing: its lowest and highest height, how long it takes
    /// to rise, and how far into its swing it starts.
    private var swings: [(low: CGFloat, high: CGFloat, rise: Double, lead: Double)] = []
    private(set) var motionStart: CFTimeInterval = 0
    /// Set once the view has joined the shared wave, so a hide, a cover or a
    /// display change does not start that wave over.
    private var joinedWave = false
    /// Heights copied from the wave already on screen. Kept through the frames
    /// that show this window, then dropped so the next level can move on.
    private var pinnedHeights: [CGFloat]?
    private lazy var clock = NotchDecorativeClock { [weak self] time in self?.step(at: time) }

    /// Every copy of the wave, the island and the ones on other displays,
    /// measures from this instant. Each copy keeping its own start made the
    /// bars jump when the windows traded places.
    private static let waveOrigin: CFTimeInterval = CACurrentMediaTime()
    static let holdWaveNotification = Notification.Name("NotchEqualizerHoldWave")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        visibilityObservers.forEach(NotificationCenter.default.removeObserver)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(animates: Bool, bars count: Int, barWidth: CGFloat, height: CGFloat,
                   tint: NSColor, levels: [Double]? = nil, settlesAfter: TimeInterval? = nil) {
        let count = max(1, count)
        let nextTint = tint.cgColor
        if !animates || (!self.animates && animates) || settlesAfter == nil
            || bars.count != count || (currentTint != nil && currentTint != nextTint) {
            settled = false
            settleOrigin = CACurrentMediaTime()
        }
        self.animates = animates
        self.levels = levels
        self.settlesAfter = settlesAfter
        self.barWidth = barWidth
        self.height = height
        currentTint = nextTint
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if bars.count != count {
            bars.forEach { $0.removeFromSuperlayer() }
            bars = (0..<count).map { _ in
                let bar = CALayer()
                layer?.addSublayer(bar)
                return bar
            }
        }
        for bar in bars { bar.backgroundColor = nextTint }
        CATransaction.commit()
        updateBars()
    }

    func stop() {
        animates = false
        levels = nil
        settled = false
        updateBars()
        visibilityObservers.forEach(NotificationCenter.default.removeObserver)
        visibilityObservers = []
    }

    /// Draws the wave in its present pose. A display change asks for this
    /// while the copy is still covered, so uncovering it does not blink dots.
    func refreshMotion() { updateBars() }

    func barHeights() -> [CGFloat] { bars.map(\.bounds.height) }

    /// Shows `heights` until the window is on screen and the pose is let go.
    /// The island then covers a copy without the bars jumping to their own reading.
    func adopt(heights: [CGFloat]) {
        guard heights.count == bars.count else { return }
        pinnedHeights = heights
        updateBars()
    }

    func releasePose() { pinnedHeights = nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        visibilityObservers.forEach(NotificationCenter.default.removeObserver)
        visibilityObservers = []
        if let window {
            let names = [NSWindow.didChangeOcclusionStateNotification, Self.holdWaveNotification]
            visibilityObservers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.updateBars()
                }
            }
        }
        updateBars()
    }

    override func viewDidHide() { super.viewDidHide(); settled = false; updateBars() }
    override func viewDidUnhide() { super.viewDidUnhide(); updateBars() }
    override func layout() { super.layout(); updateBars() }

    var isMoving: Bool { clock.isRunning }

    private func updateBars() {
        let exposed = !isHiddenOrHasHiddenAncestor
            && window?.isVisible == true && window?.occlusionState.contains(.visible) == true
        // Offscreen only to change displays: keep the pose. Dropping to dots
        // and rising again is the blink while music plays.
        let held = (window as? NotchWaveHold)?.holdsWave == true
        let moving = animates && (exposed || held)
        let live = moving ? levels.flatMap { $0.isEmpty ? nil : $0 } : nil
        let center = Double(bars.count - 1) / 2
        swings = bars.indices.map { index in
            let distance = abs(Double(index) - center) / max(1, center)
            let envelope = pow(1 - distance, 1.5)
            return (low: max(barWidth, height * (0.12 + envelope * 0.25)),
                    high: max(barWidth, height * (0.12 + envelope * 0.88)),
                    rise: .pi / (5.2 + Double(index) * 0.61), lead: Double(index) * 0.17)
        }
        let swinging = moving && !settled && live == nil && swings.contains { $0.high > $0.low }
        if swinging, !joinedWave {
            motionStart = Self.waveOrigin
            joinedWave = true
        }
        if swinging, settleOrigin == 0 {
            settleOrigin = CACurrentMediaTime()
        }
        let now = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            var resting: CGFloat = moving ? (settled ? settledHeight(index) : swings[index].low) : barWidth
            if let live {
                let level = live[NotchAudioLevelSupport.barIndex(index, of: bars.count, bands: live.count)]
                resting = max(barWidth, height * CGFloat(0.1 + 0.9 * min(1, max(0, level))))
            } else if swinging {
                resting = swingHeight(index, at: now)
            }
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: resting)
            bar.position = CGPoint(x: CGFloat(index) * barWidth * 1.85 + barWidth / 2, y: bounds.midY)
            bar.cornerRadius = barWidth / 2
        }
        if let pinned = pinnedHeights, pinned.count == bars.count, moving {
            for (index, bar) in bars.enumerated() { bar.bounds.size.height = pinned[index] }
        } else {
            pinnedHeights = nil
        }
        CATransaction.commit()
        if swinging { clock.start(in: self) } else { clock.stop() }
    }

    private func settledHeight(_ index: Int) -> CGFloat {
        let swing = swings[index]
        guard swing.high > swing.low else { return swing.low }
        let pattern: [CGFloat] = [0.42, 0.88, 0.62, 0.34, 0.78, 0.52, 0.38]
        let fraction = pattern[index % pattern.count]
        return swing.low + (swing.high - swing.low) * fraction
    }

    private func swingHeight(_ index: Int, at time: CFTimeInterval) -> CGFloat {
        let swing = swings[index]
        guard swing.high > swing.low else { return swing.low }
        let travel = NotchDecorativeClock.swing((time - motionStart + swing.lead) / swing.rise)
        return swing.low + (swing.high - swing.low) * CGFloat(travel)
    }

    func step(at time: CFTimeInterval) {
        guard clock.isRunning, pinnedHeights == nil else { return }
        if let settlesAfter, time - settleOrigin >= settlesAfter {
            settled = true
            clock.stop()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (index, bar) in bars.enumerated() where index < swings.count {
                bar.bounds.size.height = settledHeight(index)
            }
            CATransaction.commit()
            return
        }
        var changed = false
        var heights: [CGFloat] = []
        heights.reserveCapacity(bars.count)
        for index in bars.indices where index < swings.count {
            let next = swingHeight(index, at: time)
            heights.append(next)
            if abs(bars[index].bounds.size.height - next) >= 0.25 { changed = true }
        }
        guard changed else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, height) in heights.enumerated() {
            bars[index].bounds.size.height = height
        }
        CATransaction.commit()
    }
}

/// A window offscreen only to change displays. The music wave reads this
/// and keeps its pose instead of falling to dots.
protocol NotchWaveHold: AnyObject {
    var holdsWave: Bool { get }
}

extension NSView {
    /// The equalizers under this view draw their present pose. A hosting view
    /// keeps them as descendants, including a copy another display is showing.
    func refreshEqualizerMotion() {
        if let bars = self as? NotchEqualizerView { bars.refreshMotion() }
        subviews.forEach { $0.refreshEqualizerMotion() }
    }

    func collectEqualizerHeights() -> [[CGFloat]] {
        var found: [[CGFloat]] = []
        if let bars = self as? NotchEqualizerView { found.append(bars.barHeights()) }
        subviews.forEach { found.append(contentsOf: $0.collectEqualizerHeights()) }
        return found
    }

    func adoptEqualizerHeights(_ heights: [[CGFloat]]) {
        var remaining = heights
        adoptEqualizerHeights(from: &remaining)
    }

    private func adoptEqualizerHeights(from heights: inout [[CGFloat]]) {
        if let bars = self as? NotchEqualizerView, !heights.isEmpty {
            bars.adopt(heights: heights.removeFirst())
        }
        subviews.forEach { $0.adoptEqualizerHeights(from: &heights) }
    }

    func releaseEqualizerPose() {
        if let bars = self as? NotchEqualizerView { bars.releasePose() }
        subviews.forEach { $0.releaseEqualizerPose() }
    }
}
