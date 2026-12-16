// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// How the script moves: at a steady pace, only while the reader is heard,
/// or word by word as speech recognition follows along.
enum TeleprompterMode: String, CaseIterable {
    case classic, voice, tracking

    static func sanitized(_ raw: String?) -> Self { raw.flatMap(Self.init(rawValue:)) ?? .classic }

    var needsMicrophone: Bool { self != .classic }
    var needsSpeechRecognition: Bool { self == .tracking }
}

/// Where the overlay sits: hanging under the camera, or a window the reader
/// drags anywhere.
enum TeleprompterPlacement: String, CaseIterable {
    case notch, floating

    static func sanitized(_ raw: String?) -> Self { raw.flatMap(Self.init(rawValue:)) ?? .notch }
}

/// One word of a page: where it sits in the page text, for highlighting, and
/// the form spoken words are compared in.
struct TeleprompterWord: Equatable {
    let range: NSRange
    let key: String
}

enum TeleprompterSupport {
    static let widthRange: ClosedRange<Double> = 280...800
    static let heightRange: ClosedRange<Double> = 80...400
    static let textSizeRange: ClosedRange<Double> = 14...48
    static let opacityRange: ClosedRange<Double> = 0.3...1
    static let speedRange: ClosedRange<Double> = 1...10
    static let countdownChoices = [0, 3, 5, 10]
    static let defaultWidth = 420.0
    static let defaultHeight = 150.0
    static let defaultTextSize = 24.0
    static let defaultOpacity = 0.9
    static let defaultSpeed = 3.0
    static let defaultCountdown = 3
    /// A page break is a line holding only this marker.
    static let pageBreak = "---"
    /// Line height as a multiple of the point size, shared by the layout and
    /// the scroll pace.
    static let lineSpacing = 1.3
    /// Where the line being read rests, as a share of the visible height.
    static let readingLine = 0.3

    static func clamped(_ value: Double, to range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    static func sanitizedCountdown(_ seconds: Int) -> Int {
        countdownChoices.contains(seconds) ? seconds : defaultCountdown
    }

    /// Pages of the script, split on marker lines; blank pages are dropped.
    static func pages(from script: String) -> [String] {
        var pages: [String] = []
        var current: [Substring] = []
        func flush() {
            let page = current.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !page.isEmpty { pages.append(page) }
            current = []
        }
        for line in script.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces) == pageBreak { flush() } else { current.append(line) }
        }
        flush()
        return pages
    }

    /// Lowercased, without accents or punctuation, so "Hello," matches the
    /// recognizer's "hello" and "café" its "cafe".
    static func key(_ word: some StringProtocol) -> String {
        String(word).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init).joined()
    }

    static func words(in page: String) -> [TeleprompterWord] {
        var words: [TeleprompterWord] = []
        let text = page as NSString
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byWords) { word, range, _, _ in
            guard let word else { return }
            let key = key(word)
            if !key.isEmpty { words.append(TeleprompterWord(range: range, key: key)) }
        }
        return words
    }

    /// Points per second for the steady modes: speed 1 moves about a sixth of
    /// a line each second, speed 10 one and a half lines.
    static func pointsPerSecond(speed: Double, textSize: Double) -> Double {
        let speed = clamped(speed, to: speedRange, fallback: defaultSpeed)
        let size = clamped(textSize, to: textSizeRange, fallback: defaultTextSize)
        return speed * 0.15 * size * lineSpacing
    }

    /// The scroll origin that puts a line at the reading position, never
    /// before the top of the text.
    static func scrollOffset(revealing lineTop: Double, visibleHeight: Double) -> Double {
        max(0, lineTop - visibleHeight * readingLine)
    }

    /// The overlay frame, centered under the camera. `top` is where the
    /// notch or the menu bar ends, whichever is lower; the floating window
    /// starts in the same spot and the reader moves it from there.
    static func frame(width: Double, height: Double, screen: CGRect, top: Double) -> CGRect {
        let top = min(max(top, screen.minY + 1), screen.maxY)
        let width = min(clamped(width, to: widthRange, fallback: defaultWidth), max(1, screen.width - 16))
        let height = min(clamped(height, to: heightRange, fallback: defaultHeight), max(1, top - screen.minY - 16))
        return CGRect(x: (screen.midX - width / 2).rounded(), y: top - height, width: width, height: height)
    }
}

/// Follows the reader through a page from what speech recognition hears.
/// Each new recognized word is looked for a little ahead of the last match,
/// so a skipped or misheard word does not stall the page and a word repeated
/// later in the script is not jumped to.
struct TeleprompterTracker {
    static let lookahead = 12

    private(set) var position = 0
    /// The words of the current request already acted on.
    private var heard: [String] = []
    let keys: [String]

    init(keys: [String]) { self.keys = keys }

    var isFinished: Bool { position >= keys.count }

    /// `transcript` is the whole text of the current recognition request.
    /// Returns true when the position moved.
    @discardableResult
    mutating func update(transcript: String) -> Bool {
        let spoken = transcript.split(whereSeparator: { $0.isWhitespace }).map(TeleprompterSupport.key).filter { !$0.isEmpty }
        // A partial result can revise its last words. Only words past what
        // both versions share are new; what was matched before stays.
        let shared = zip(heard, spoken).prefix { $0 == $1 }.count
        let start = position
        for word in spoken.dropFirst(shared) {
            let end = min(keys.count, position + Self.lookahead)
            guard position < end else { break }
            if let match = (position..<end).first(where: { Self.matches(word, keys[$0]) }) {
                position = match + 1
            }
        }
        heard = spoken
        return position != start
    }

    /// A new recognition request starts its transcript from nothing.
    mutating func beginRequest() { heard = [] }

    mutating func reset(to position: Int = 0) {
        self.position = min(max(0, position), keys.count)
        heard = []
    }

    static func matches(_ spoken: String, _ script: String) -> Bool {
        if spoken == script { return true }
        let shorter = min(spoken.count, script.count)
        // Numbers and short words must match exactly: "a" is not "and".
        guard shorter >= 4 else { return false }
        if spoken.hasPrefix(script) || script.hasPrefix(spoken) { return true }
        return shorter >= 5 && isOneEditApart(Array(spoken), Array(script))
    }

    /// One letter changed, added or dropped: the usual recognizer slip.
    private static func isOneEditApart(_ a: [Character], _ b: [Character]) -> Bool {
        guard abs(a.count - b.count) <= 1 else { return false }
        let prefix = zip(a, b).prefix { $0 == $1 }.count
        let rest = (a.dropFirst(prefix), b.dropFirst(prefix))
        if a.count == b.count { return rest.0.dropFirst() == rest.1.dropFirst() }
        return a.count > b.count ? rest.0.dropFirst() == rest.1 : rest.0 == rest.1.dropFirst()
    }
}

/// Decides from input levels whether the reader is speaking. A short hold
/// bridges the gaps between words so the page does not stutter.
struct TeleprompterVoiceGate {
    static let threshold: Float = -42
    static let hold: TimeInterval = 0.6

    private(set) var isSpeaking = false
    private var lastLoud: TimeInterval?

    @discardableResult
    mutating func update(decibels: Float, at time: TimeInterval) -> Bool {
        if decibels.isFinite, decibels > Self.threshold { lastLoud = time }
        isSpeaking = lastLoud.map { time >= $0 && time - $0 <= Self.hold } ?? false
        return isSpeaking
    }

    /// Root mean square level of one channel, in decibels full scale.
    static func decibels(_ samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return -.infinity }
        let power = samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count)
        return power > 0 ? 10 * log10(power) : -.infinity
    }
}
