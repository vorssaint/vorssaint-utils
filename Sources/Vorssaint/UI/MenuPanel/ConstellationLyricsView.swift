// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Lyrics as a constellation: every word of the current line is a star joined
/// to its neighbours by thin lines. The word being sung swells into a glowing
/// headline with a halo and sends a ring out through the sky, a bright thread
/// is drawn along the line from star to star as it is sung, and the view drifts
/// toward the word being sung. The line that ended fades behind the new one.
/// Word timing is estimated from the line's timing, weighted by word length,
/// since catalogs time whole lines.
struct ConstellationLyricsView: View {
    @Environment(\.lyricsAnimationsActive) private var active
    let lyrics: NotchLyrics
    let playback: NotchPlayback
    let offset: Double
    /// A smaller band for the lock screen, between its clock and its login.
    var compact = false
    var accent = Color(red: 0.43, green: 0.61, blue: 1.0)
    @State private var smoother = LyricsPlaybackSmoother()

    private var glow: Color { accent }
    /// Idle stars and lines: the accent washed toward white.
    private var soft: Color {
        Color(nsColor: NSColor(accent).blended(withFraction: 0.55, of: .white) ?? .white)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !playback.isPlaying || !active)) { context in
            Canvas { gc, size in
                draw(&gc, size: size, now: context.date, position: smoother.position(playback, at: context.date))
            }
        }
    }

    /// Where a line's words sit: jittered rows in reading order, steady for the line.
    private struct Sky {
        let words: [String]
        let points: [CGPoint]
        let links: [(Int, Int)]
    }

    private func sky(index: Int, text: String, size: CGSize) -> Sky {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var rng = LyricsSeed(state: UInt64(truncatingIfNeeded: index) &* 7919 &+ UInt64(words.count))
        let area = compact
            ? CGRect(x: size.width * 0.1, y: size.height * 0.27, width: size.width * 0.8, height: size.height * 0.24)
            : CGRect(x: size.width * 0.12, y: size.height * 0.22, width: size.width * 0.76, height: size.height * 0.56)
        let columns = max(2, Int(ceil(sqrt(Double(words.count) * 1.7))))
        let rows = max(1, Int(ceil(Double(words.count) / Double(columns))))
        let cell = CGSize(width: area.width / CGFloat(columns), height: area.height / CGFloat(rows))
        let points: [CGPoint] = words.indices.map { i in
            let column = i % columns, row = i / columns
            let jx = CGFloat.random(in: -0.32...0.32, using: &rng), jy = CGFloat.random(in: -0.32...0.32, using: &rng)
            return CGPoint(x: area.minX + (CGFloat(column) + 0.5 + jx) * cell.width,
                           y: area.minY + (CGFloat(row) + 0.5 + jy) * cell.height)
        }
        var links: [(Int, Int)] = words.indices.dropLast().map { ($0, $0 + 1) }
        for i in words.indices where words.count > 3 {
            if Double.random(in: 0...1, using: &rng) < 0.45 {
                let j = (i + 2 + Int.random(in: 0...2, using: &rng)) % words.count
                if j != i, !links.contains(where: { ($0.0, $0.1) == (i, j) || ($0.0, $0.1) == (j, i) }) { links.append((i, j)) }
            }
        }
        return Sky(words: words, points: points, links: links)
    }

    private func draw(_ gc: inout GraphicsContext, size: CGSize, now: Date, position: Double) {
        guard let clock = LyricsLineClock(lyrics: lyrics, position: position, offset: offset),
              !clock.words.isEmpty else { return }
        let time = now.timeIntervalSinceReferenceDate
        let scale: CGFloat = compact ? 0.55 : 1
        let appear = min(1, max(0, (clock.position - clock.start) / 0.6))
        let current = sky(index: clock.index, text: clock.text, size: size)
        let progress = clock.progress
        let edges = clock.edges

        // The sky drifts toward the word being sung, and slowly closes in over the line.
        let active = edges.lastIndex { progress >= $0.start } ?? 0
        let edge = edges[min(active, edges.count - 1)]
        let within = min(1, max(0, (progress - edge.start) / max(0.0001, edge.end - edge.start)))
        let nextPoint = current.points[min(active + 1, current.points.count - 1)]
        let focus = CGPoint(x: current.points[active].x + (nextPoint.x - current.points[active].x) * within,
                            y: current.points[active].y + (nextPoint.y - current.points[active].y) * within)
        let pull: CGFloat = compact ? 0.1 : 0.22
        let drift = CGSize(width: (size.width / 2 - focus.x) * pull, height: (size.height / 2 - focus.y) * pull)
        let closing = 1 + 0.07 * CGFloat(progress)

        dust(&gc, size: size, time: time, scale: scale, alpha: appear)

        gc.translateBy(x: size.width / 2 + drift.width, y: size.height / 2 + drift.height)
        gc.scaleBy(x: closing, y: closing)
        gc.translateBy(x: -size.width / 2, y: -size.height / 2)

        // The line that just ended lingers a moment, easing back and out.
        if clock.index > 0 {
            let fade = 1 - min(1, max(0, (clock.position - clock.start) / 0.55))
            if fade > 0.01 {
                let ghost = sky(index: clock.index - 1, text: lyrics.lines[clock.index - 1].text, size: size)
                var layer = gc
                layer.opacity = 0.55 * fade
                drawLine(&layer, ghost, progress: 1, edges: ghost.words.map { _ in (0, 1) }, appear: 1, time: time,
                         scale: scale * (1 - 0.06 * (1 - fade)), calm: true)
            }
        }
        drawLine(&gc, current, progress: progress, edges: edges, appear: appear, time: time, scale: scale, calm: false)
    }

    /// Faint motes drifting up through the sky, in screen space.
    private func dust(_ gc: inout GraphicsContext, size: CGSize, time: Double, scale: CGFloat, alpha: Double) {
        var rng = LyricsSeed(state: 424_242)
        for _ in 0..<(compact ? 18 : 46) {
            let x = Double.random(in: 0...1, using: &rng), y = Double.random(in: 0...1, using: &rng)
            let speed = Double.random(in: 0.01...0.035, using: &rng), phase = Double.random(in: 0..<6.28, using: &rng)
            let radius = CGFloat.random(in: 0.5...1.7, using: &rng) * scale
            let rise = (y - time * speed).truncatingRemainder(dividingBy: 1)
            let py = (rise < 0 ? rise + 1 : rise) * size.height
            let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * sin(time * 1.6 + phase))
            gc.fill(Path(ellipseIn: CGRect(x: x * size.width - radius, y: py - radius, width: radius * 2, height: radius * 2)),
                    with: .color(soft.opacity(0.35 * twinkle * alpha)))
        }
    }

    private func drawLine(_ gc: inout GraphicsContext, _ sky: Sky, progress: Double, edges: [(start: Double, end: Double)],
                          appear: Double, time: Double, scale: CGFloat, calm: Bool) {
        let words = sky.words, points = sky.points
        let emphasis: [Double] = calm ? words.map { _ in 0 } : edges.map { edge in
            if progress >= edge.start && progress <= edge.end { return 1 }
            let distance = progress < edge.start ? edge.start - progress : progress - edge.end
            return max(0, 1 - distance / 0.16)
        }
        let reached = edges.map { progress >= $0.start }

        // The sky's own lines, faint; brighter where the song has been.
        for (a, b) in sky.links {
            let seen = reached[a] || reached[b]
            var path = Path()
            path.move(to: points[a]); path.addLine(to: points[b])
            gc.stroke(path, with: .color(soft.opacity((seen ? 0.5 : 0.2) * appear)), lineWidth: 1.1 * scale)
        }
        // A bright thread runs along the line to the word being sung, with a spark at its head.
        if !calm {
            for i in 0..<max(0, words.count - 1) where reached[i] {
                let edge = edges[i]
                let t = min(1, max(0, (progress - edge.start) / max(0.0001, edge.end - edge.start)))
                let head = CGPoint(x: points[i].x + (points[i + 1].x - points[i].x) * t,
                                   y: points[i].y + (points[i + 1].y - points[i].y) * t)
                var path = Path()
                path.move(to: points[i]); path.addLine(to: head)
                gc.stroke(path, with: .color(glow.opacity(0.25 * appear)), style: StrokeStyle(lineWidth: 6 * scale, lineCap: .round))
                gc.stroke(path, with: .color(.white.opacity(0.85 * appear)), style: StrokeStyle(lineWidth: 1.6 * scale, lineCap: .round))
                if t < 1 {
                    gc.fill(Path(ellipseIn: CGRect(x: head.x - 4 * scale, y: head.y - 4 * scale, width: 8 * scale, height: 8 * scale)),
                            with: .color(.white.opacity(appear)))
                }
            }
        }

        for i in words.indices {
            let e = emphasis[i]
            let live = !calm && progress >= edges[i].start && progress <= edges[i].end
            // A word swells past its size as it lands, then settles.
            let landed = live ? min(1, max(0, (progress - edges[i].start) / 0.08)) : 1
            let overshoot = live ? 0.16 * sin(landed * .pi) : 0
            let size = (22 + 74 * e * e + (reached[i] ? 6 : 0)) * scale * (1 + overshoot)
            let color = e > 0.05 ? glow.opacity(0.6 + 0.4 * e) : soft.opacity(reached[i] ? 0.8 : 0.5)
            let anchor = CGPoint(x: points[i].x, y: points[i].y + size * 0.55)
            let top = e > 0.05 ? Color.white.opacity(0.75) : color.blended(with: .white, 0.28)

            if e > 0.05 {
                // The halo behind the word, and a ring that leaves it as it lands.
                gc.fill(Path(ellipseIn: CGRect(x: points[i].x - size * 1.3, y: points[i].y - size * 0.8,
                                               width: size * 2.6, height: size * 1.6)),
                        with: .radialGradient(Gradient(colors: [glow.opacity(0.32 * e * appear), glow.opacity(0)]),
                                              center: CGPoint(x: points[i].x, y: points[i].y + size * 0.2),
                                              startRadius: 0, endRadius: size * 1.3))
                if live {
                    let ring = min(1, max(0, (progress - edges[i].start) / 0.22))
                    let radius = size * (0.5 + 2.4 * ring)
                    gc.stroke(Path(ellipseIn: CGRect(x: points[i].x - radius, y: points[i].y - radius, width: radius * 2, height: radius * 2)),
                              with: .color(glow.opacity(0.55 * (1 - ring) * appear)), lineWidth: 2 * scale)
                }
            }

            let text = Text(words[i]).font(.system(size: size, weight: .bold, design: .rounded)).foregroundColor(color)
            gc.opacity = appear
            var resolved = gc.resolve(text)
            resolved.shading = .linearGradient(
                Gradient(stops: [.init(color: top, location: 0),
                                 .init(color: color, location: 0.5),
                                 .init(color: color.blended(with: .black, 0.12), location: 1)]),
                startPoint: CGPoint(x: anchor.x, y: anchor.y - size * 0.55),
                endPoint: CGPoint(x: anchor.x, y: anchor.y + size * 0.55))
            if e > 0.05 {
                gc.drawLayer { layer in
                    layer.addFilter(.shadow(color: glow.opacity(0.7 * e), radius: size * 0.3, x: 0, y: 0))
                    layer.addFilter(.shadow(color: .black.opacity(0.4 * e), radius: size * 0.18, x: 0, y: size * 0.05))
                    layer.draw(resolved, at: anchor, anchor: .center)
                }
            } else {
                gc.draw(resolved, at: anchor, anchor: .center)
            }
            gc.opacity = 1
            // Stars breathe, each on its own beat.
            let twinkle = 1 + 0.14 * sin(time * 2.6 + Double(i) * 1.7)
            star(&gc, at: points[i], radius: (6 + 12 * e) * scale * twinkle,
                 color: e > 0.05 ? glow : soft, alpha: appear)
        }
    }

    private func star(_ gc: inout GraphicsContext, at point: CGPoint, radius: CGFloat, color: Color, alpha: Double) {
        let k = radius * 0.14
        var path = Path()
        path.move(to: CGPoint(x: point.x, y: point.y - radius))
        path.addQuadCurve(to: CGPoint(x: point.x + radius, y: point.y), control: CGPoint(x: point.x + k, y: point.y - k))
        path.addQuadCurve(to: CGPoint(x: point.x, y: point.y + radius), control: CGPoint(x: point.x + k, y: point.y + k))
        path.addQuadCurve(to: CGPoint(x: point.x - radius, y: point.y), control: CGPoint(x: point.x - k, y: point.y + k))
        path.addQuadCurve(to: CGPoint(x: point.x, y: point.y - radius), control: CGPoint(x: point.x - k, y: point.y - k))
        gc.fill(path, with: .color(color.opacity(alpha)))
    }
}


private extension Color {
    /// This colour moved toward another by `amount`, keeping its own opacity.
    func blended(with other: NSColor, _ amount: CGFloat) -> Color {
        let base = NSColor(self)
        let alpha = base.alphaComponent
        let mixed = base.blended(withFraction: amount, of: other) ?? base
        return Color(nsColor: mixed.withAlphaComponent(alpha))
    }
}
