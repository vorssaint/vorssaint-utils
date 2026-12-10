// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The ways the wallpaper and the lock screen can show a lyric.
enum LyricsMode: String, CaseIterable, Identifiable {
    case constellation, scroll, typewriter, big, karaoke, pop, highlight, stack, kinetic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .constellation: return "Graph"
        case .scroll: return "Scrolling"
        case .typewriter: return "Typewriter"
        case .big: return "Big"
        case .karaoke: return "Karaoke"
        case .pop: return "Word pop"
        case .highlight: return "Highlight"
        case .stack: return "Stack"
        case .kinetic: return "Kinetic"
        }
    }

    var symbol: String {
        switch self {
        case .constellation: return "sparkles"
        case .scroll: return "text.alignleft"
        case .typewriter: return "keyboard"
        case .big: return "textformat.size.larger"
        case .karaoke: return "music.mic"
        case .pop: return "bubbles.and.sparkles"
        case .highlight: return "highlighter"
        case .stack: return "list.bullet.indent"
        case .kinetic: return "wand.and.rays"
        }
    }

    /// A stored choice from an earlier build, or none, still reads as a mode.
    static func from(_ stored: String) -> LyricsMode {
        LyricsMode(rawValue: stored) ?? (stored == "classic" ? .scroll : .constellation)
    }

    static var current: LyricsMode {
        from(UserDefaults.standard.string(forKey: DefaultsKey.lyricsWallpaperStyle) ?? "")
    }

    var next: LyricsMode {
        let all = Self.allCases
        return all[((all.firstIndex(of: self) ?? 0) + 1) % all.count]
    }
}

/// Where the current line stands: its words, how far through it the song is,
/// and its neighbours. Catalogs time whole lines, so each word's moment is
/// estimated from its length, with a pause after punctuation.
struct LyricsLineClock {
    let index: Int
    let text: String
    let words: [String]
    let progress: Double
    let edges: [(start: Double, end: Double)]
    let previous: String?
    let next: String?
    /// Where the song stood and when the line began, in seconds.
    let position: Double
    let start: Double

    init?(lyrics: NotchLyrics, playback: NotchPlayback, offset: Double, date: Date) {
        self.init(lyrics: lyrics, position: playback.position(at: date), offset: offset)
    }

    init?(lyrics: NotchLyrics, position: Double, offset: Double) {
        guard let i = lyrics.activeIndex(at: position, offset: offset) else { return nil }
        index = i
        text = lyrics.lines[i].text
        words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        previous = i > 0 ? lyrics.lines[i - 1].text : nil
        next = i + 1 < lyrics.lines.count ? lyrics.lines[i + 1].text : nil
        let start = lyrics.lines[i].time + offset
        self.position = position
        self.start = start
        let end = i + 1 < lyrics.lines.count ? lyrics.lines[i + 1].time + offset : start + 5
        let gap = max(end - start, 0.8)
        let natural = Double(words.count) * 0.6 + 1
        let spoken = gap <= natural + 2 ? gap * 0.94 : natural
        progress = min(1, max(0, (position - start) / spoken))
        let weights = words.map { word -> Double in
            let pause = word.last.map { ",.;:!?…".contains($0) } == true ? 1.5 : 0
            return Self.syllables(in: word) + pause
        }
        let total = max(weights.reduce(0, +), 1)
        var run = 0.0
        edges = weights.map { weight in
            defer { run += weight }
            return (run / total, (run + weight) / total)
        }
    }
}

extension LyricsLineClock {
    /// A word's sung length, counted in syllables: runs of vowels in Latin
    /// text, and half the characters elsewhere, where vowels do not mark them.
    static func syllables(in word: String) -> Double {
        let letters = word.lowercased().filter(\.isLetter)
        guard !letters.isEmpty else { return 1 }
        let latin = letters.allSatisfy { $0.isASCII }
        guard latin else { return max(1, Double(letters.count) / 2) }
        var count = 0
        var inVowel = false
        for character in letters {
            let vowel = "aeiouy".contains(character)
            if vowel && !inVowel { count += 1 }
            inVowel = vowel
        }
        // A silent final e does not add a beat.
        if letters.hasSuffix("e"), !letters.hasSuffix("le"), count > 1 { count -= 1 }
        return Double(max(1, count))
    }
}

/// Words laid out in centred rows that wrap, so a line can reveal word by
/// word without the rest moving.
struct FlowLayout: Layout {
    var spacing: CGFloat = 12
    var lineSpacing: CGFloat = 8

    private struct Row { var indices: [Int] = []; var sizes: [CGSize] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? 0 : spacing
            if rows[rows.count - 1].width + extra + size.width > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let gap = rows[rows.count - 1].indices.isEmpty ? 0 : spacing
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].sizes.append(size)
            rows[rows.count - 1].width += gap + size.width
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 10_000
        let rows = rows(width: width, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(0, rows.count - 1)) * lineSpacing
        return CGSize(width: proposal.width ?? (rows.map(\.width).max() ?? 0), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for (slot, index) in row.indices.enumerated() {
                let size = row.sizes[slot]
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }
}

/// Picks the view for a mode. The graph and the scrolling column keep their
/// own views; the rest are text modes that share one clock.
struct LyricsModeView: View {
    let mode: LyricsMode
    let lyrics: NotchLyrics
    let playback: NotchPlayback
    let offset: Double
    let accent: Color
    var compact = false

    var body: some View {
        switch mode {
        case .constellation:
            ConstellationLyricsView(lyrics: lyrics, playback: playback, offset: offset, compact: compact, accent: accent)
        case .scroll:
            ScrollLyricsView(lyrics: lyrics, playback: playback, offset: offset, compact: compact)
        default:
            LyricsTextModeView(mode: mode, lyrics: lyrics, playback: playback, offset: offset, accent: accent)
        }
    }
}

struct LyricsTextModeView: View {
    @Environment(\.lyricsAnimationsActive) private var active
    let mode: LyricsMode
    let lyrics: NotchLyrics
    let playback: NotchPlayback
    let offset: Double
    let accent: Color
    @State private var smoother = LyricsPlaybackSmoother()

    var body: some View {
        GeometryReader { proxy in
            let unit = max(proxy.size.height / 10, 8)
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !playback.isPlaying || !active)) { context in
                if let clock = LyricsLineClock(lyrics: lyrics, position: smoother.position(playback, at: context.date),
                                               offset: offset) {
                    content(clock, unit: unit, date: context.date)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .animation(.spring(response: 0.5, dampingFraction: 0.82), value: clock.index)
                }
            }
        }
    }

    @ViewBuilder private func content(_ clock: LyricsLineClock, unit: CGFloat, date: Date) -> some View {
        switch mode {
        case .typewriter: typewriter(clock, unit: unit, date: date)
        case .big: big(clock, unit: unit)
        case .karaoke: karaoke(clock, unit: unit)
        case .pop: pop(clock, unit: unit)
        case .highlight: highlight(clock, unit: unit)
        case .kinetic: kinetic(clock, unit: unit)
        default: stack(clock, unit: unit)
        }
    }

    // MARK: Typewriter

    private func typewriter(_ clock: LyricsLineClock, unit: CGFloat, date: Date) -> some View {
        let total = clock.text.count
        let typed = min(total, Int(min(1, clock.progress / 0.85) * Double(total) + 0.5))
        let cursor = Int(date.timeIntervalSinceReferenceDate * 2) % 2 == 0 ? "▍" : " "
        return VStack(alignment: .leading, spacing: unit * 0.4) {
            if let previous = clock.previous {
                Text(previous).font(.system(size: unit * 0.36, weight: .regular, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.3)).lineLimit(2)
            }
            Text(String(clock.text.prefix(typed)) + cursor)
                .font(.system(size: unit * 0.6, weight: .semibold, design: .monospaced))
                .foregroundStyle(lyricFace(.white)).lyricDepth(unit * 0.6).multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: Big

    private func big(_ clock: LyricsLineClock, unit: CGFloat) -> some View {
        Text(clock.text.isEmpty ? "♪" : clock.text)
            .font(.system(size: unit * 2.6, weight: .heavy, design: .rounded))
            .minimumScaleFactor(0.2).lineLimit(5).multilineTextAlignment(.center)
            .foregroundStyle(lyricFace(.white)).lyricDepth(unit * 2.6).shadow(color: accent.opacity(0.6), radius: 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(clock.index)
            .transition(.asymmetric(insertion: .scale(scale: 0.88).combined(with: .opacity), removal: .opacity))
    }

    // MARK: Karaoke

    private func karaoke(_ clock: LyricsLineClock, unit: CGFloat) -> some View {
        VStack(spacing: unit * 0.5) {
            FlowLayout(spacing: unit * 0.28, lineSpacing: unit * 0.12) {
                ForEach(Array(clock.words.enumerated()), id: \.offset) { index, word in
                    let edge = clock.edges[index]
                    let fill = min(1, max(0, (clock.progress - edge.start) / max(0.0001, edge.end - edge.start)))
                    Text(word).font(.system(size: unit * 0.82, weight: .bold, design: .rounded))
                        .foregroundStyle(lyricFace(fill >= 1 ? accent : (fill > 0 ? Color.white : Color.white.opacity(0.35)),
                                                   lift: fill > 0 ? 0.9 : 0.4))
                        .lyricDepth(unit * 0.82, strength: fill > 0 ? 1 : 0.5)
                        .scaleEffect(fill > 0 && fill < 1 ? 1.08 : 1)
                }
            }
            if let next = clock.next {
                Text(next).font(.system(size: unit * 0.36, weight: .medium)).lineLimit(2)
                    .multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.4))
            }
        }
        .padding(.horizontal, unit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Word pop

    private func pop(_ clock: LyricsLineClock, unit: CGFloat) -> some View {
        FlowLayout(spacing: unit * 0.3, lineSpacing: unit * 0.1) {
            ForEach(Array(clock.words.enumerated()), id: \.offset) { index, word in
                let edge = clock.edges[index]
                let t = min(1, max(0, (clock.progress - edge.start) / 0.12))
                let latest = clock.progress >= edge.start && clock.progress <= edge.end
                // Overshoots a little as it lands, then settles.
                let scale = t <= 0 ? 0.001 : 0.45 + 0.55 * (1 - pow(1 - t, 3)) + 0.14 * sin(t * .pi)
                Text(word).font(.system(size: unit * 0.98, weight: .heavy, design: .rounded))
                    .foregroundStyle(lyricFace(latest ? accent : .white))
                    .lyricDepth(unit * 0.98)
                    .scaleEffect(scale).opacity(min(1, t * 3))
            }
        }
        .padding(.horizontal, unit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Highlight

    private func highlight(_ clock: LyricsLineClock, unit: CGFloat) -> some View {
        Text(clock.text.isEmpty ? "♪" : clock.text)
            .font(.system(size: unit * 0.72, weight: .bold, design: .rounded))
            .multilineTextAlignment(.center).foregroundStyle(.black.opacity(0.88))
            .padding(.horizontal, unit * 0.55).padding(.vertical, unit * 0.34)
            .background(RoundedRectangle(cornerRadius: unit * 0.38, style: .continuous)
                .fill(LinearGradient(colors: [.white, .white.opacity(0.9)], startPoint: .top, endPoint: .bottom)))
            .shadow(color: .black.opacity(0.35), radius: 0, x: unit * 0.03, y: unit * 0.07)
            .shadow(color: accent.opacity(0.5), radius: 26, y: 8)
            .padding(.horizontal, unit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(clock.index)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: Kinetic

    /// Size, height and opacity of a word `depth` places back from the one
    /// being sung, which sits at depth zero: each word that follows it pushes
    /// the earlier ones up the screen, smaller and fainter, until they leave.
    private static func kineticSlot(_ depth: Double) -> (size: Double, y: Double, alpha: Double) {
        let sizes = [1.9, 0.78, 0.55, 0.4], heights = [0.5, -0.62, -1.1, -1.45], alphas = [1.0, 0.62, 0.3, 0.0]
        let d = min(3, max(0, depth))
        let low = Int(d), high = min(3, low + 1), t = d - Double(low)
        func mix(_ values: [Double]) -> Double { values[low] + (values[high] - values[low]) * t }
        return (mix(sizes), mix(heights), mix(alphas))
    }

    /// One word at a time, large and heavy over the cover, as it is sung: it
    /// lands out of a blur with a few streaks of light behind it, and the
    /// words before it step up and back.
    private func kinetic(_ clock: LyricsLineClock, unit: CGFloat) -> some View {
        let words = clock.words
        let current = clock.edges.lastIndex { clock.progress >= $0.start } ?? 0
        let edge = clock.edges.isEmpty ? (start: 0.0, end: 1.0) : clock.edges[min(current, clock.edges.count - 1)]
        let arrive = min(1, max(0, (clock.progress - edge.start) / 0.09))
        let eased = 1 - pow(1 - arrive, 3)
        let shown: [Int] = words.isEmpty ? [] : Array(max(0, current - 3)...min(current, words.count - 1))
        return ZStack {
            kineticStreaks(seed: clock.index * 131 + current * 17, eased: eased)
            ForEach(shown, id: \.self) { i in
                kineticWord(words[i], isCurrent: i == current, behind: current - 1 - i, spread: i * 37 + clock.index * 11,
                            arrive: arrive, eased: eased, unit: unit)
            }
            if words.isEmpty { Text("♪").font(.system(size: unit * 1.6, weight: .heavy)).foregroundStyle(.white.opacity(0.4)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(clock.index)
        .transition(.opacity)
    }

    /// A few streaks of light thrown out behind a landing word.
    private func kineticStreaks(seed: Int, eased: Double) -> some View {
        Canvas { gc, size in
            var rng = LyricsSeed(state: UInt64(truncatingIfNeeded: seed))
            let width = Double(size.width)
            let center = CGPoint(x: size.width / 2, y: size.height * 0.62)
            for _ in 0..<10 {
                let angle = Double.random(in: 0..<(2 * .pi), using: &rng)
                let near = Double.random(in: 0.12...0.4, using: &rng) * width + eased * width * 0.06
                let length = Double.random(in: 0.04...0.16, using: &rng) * width * (1 - eased * 0.5)
                let dx = cos(angle), dy = sin(angle) * 0.55
                var path = Path()
                path.move(to: CGPoint(x: center.x + dx * near, y: center.y + dy * near))
                path.addLine(to: CGPoint(x: center.x + dx * (near + length), y: center.y + dy * (near + length)))
                gc.stroke(path, with: .color(.white.opacity(0.55 * (1 - eased))), lineWidth: 1.2)
            }
        }
        .allowsHitTesting(false)
    }

    private func kineticWord(_ word: String, isCurrent: Bool, behind: Int, spread: Int, arrive: Double, eased: Double,
                             unit: CGFloat) -> some View {
        let depth = isCurrent ? 0 : Double(behind) + eased
        let slot = Self.kineticSlot(depth)
        let wobble = CGFloat((spread % 7) - 3) * unit * 0.2
        let size = unit * CGFloat(slot.size)
        let lift = isCurrent ? CGFloat(1 - eased) : 0
        let face: LinearGradient = lyricFace(isCurrent ? Color.white : accent.opacity(0.9))
        return Text(word)
            .font(.system(size: size, weight: .heavy))
            .tracking(-size * 0.03)
            .lineLimit(1).minimumScaleFactor(0.3)
            .foregroundStyle(face)
            .lyricDepth(size, strength: isCurrent ? 1 : 0.3)
            .shadow(color: accent.opacity(isCurrent ? 0.55 : 0), radius: unit * 0.9)
            .scaleEffect(1 + lift * 0.38)
            .blur(radius: lift * unit * 0.5)
            .opacity(isCurrent ? min(1, arrive * 2.5) : slot.alpha)
            .offset(x: wobble * (isCurrent ? 0.5 : 1.3), y: unit * CGFloat(slot.y) + lift * unit * 0.3)
    }

    // MARK: Stack

    private func stack(_ clock: LyricsLineClock, unit: CGFloat) -> some View {
        let active = clock.index
        let range = max(0, active - 2)...min(lyrics.lines.count - 1, active + 2)
        return ZStack {
            ForEach(Array(range), id: \.self) { index in
                let distance = index - active
                let text = lyrics.lines[index].text
                Text(text.isEmpty ? "♪" : text)
                    .font(.system(size: unit * (distance == 0 ? 0.95 : 0.52), weight: .bold, design: .rounded))
                    .foregroundStyle(distance == 0 ? AnyShapeStyle(lyricFace(.white))
                                     : AnyShapeStyle(Color.white.opacity(max(0.12, 0.34 - Double(abs(distance) - 1) * 0.14))))
                    .lyricDepth(distance == 0 ? unit * 0.95 : 0, strength: distance == 0 ? 1 : 0)
                    .shadow(color: distance == 0 ? accent.opacity(0.7) : .clear, radius: 18)
                    .multilineTextAlignment(.center).lineLimit(2).padding(.horizontal, unit)
                    .offset(y: CGFloat(distance) * unit * 1.6)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}


/// The face of a lyric: lit at the top, settling into its colour and a shade
/// deeper at the base, so flat text reads as a raised surface.
func lyricFace(_ base: Color, lift: Double = 0.9) -> LinearGradient {
    LinearGradient(stops: [.init(color: .white.opacity(lift * 0.45), location: 0),
                           .init(color: base, location: 0.45),
                           .init(color: base.opacity(0.88), location: 1)],
                   startPoint: .top, endPoint: .bottom)
}

extension View {
    /// Depth for lyric text: a two-step extrusion down and to the right, and a
    /// soft shadow under it. `size` is the font size; zero strength draws none.
    @ViewBuilder func lyricDepth(_ size: CGFloat, strength: Double = 1) -> some View {
        if strength <= 0 {
            self
        } else {
            self.shadow(color: .black.opacity(0.4 * strength), radius: max(1, size * 0.16), x: 0, y: size * 0.05)
        }
    }
}


/// A repeatable run of numbers for a view's scatter, so the same moment draws the same way.
struct LyricsSeed: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
