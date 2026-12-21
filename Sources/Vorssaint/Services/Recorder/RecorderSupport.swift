// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Accelerate
import CoreGraphics
import CoreMedia
import Foundation
import ImageIO

/// Lets cancellation win while an asynchronous capture start is suspended.
/// Stop waits for start to leave its await points before closing the writer,
/// so no late stream can append after the recording file was finalized.
final class RecorderStartGate: @unchecked Sendable {
    private enum Finalizer {
        case startFailure
        case stop
    }

    private let lock = NSLock()
    private var starting = false
    private var cancelled = false
    private var finalizer: Finalizer?
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func begin() -> Bool {
        lock.withLock {
            guard !cancelled, !starting else { return false }
            starting = true
            return true
        }
    }

    var isAuthorized: Bool {
        lock.withLock { !cancelled }
    }

    /// Start failure and Stop race for exactly one right to terminalize the
    /// writer. Whichever arrives second must leave it alone.
    func claimStartFailure() -> Bool {
        lock.withLock {
            guard finalizer == nil else { return false }
            cancelled = true
            finalizer = .startFailure
            return true
        }
    }

    func cancelAndClaimStop() -> Bool {
        lock.withLock {
            cancelled = true
            guard finalizer == nil else { return false }
            finalizer = .stop
            return true
        }
    }

    func finish() {
        let continuations = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            guard starting else { return [] }
            starting = false
            defer { waiters.removeAll() }
            return waiters
        }
        continuations.forEach { $0.resume() }
    }

    func waitUntilFinished() async {
        await withCheckedContinuation { continuation in
            let resumeNow = lock.withLock { () -> Bool in
                guard starting else { return true }
                waiters.append(continuation)
                return false
            }
            if resumeNow { continuation.resume() }
        }
    }
}

/// One capture engine is used for exactly one recording. Once stopping begins,
/// queued stream callbacks stay rejected permanently instead of becoming live
/// again after `stopCapture()` returns.
struct RecorderCaptureLifecycle {
    private enum State: Equatable {
        case idle
        case starting
        case running
        case stopped
    }

    private var state: State = .idle

    var acceptsSamples: Bool { state == .starting || state == .running }
    var isRunning: Bool { state == .running }

    mutating func beginStart() -> Bool {
        guard state == .idle else { return false }
        state = .starting
        return true
    }

    mutating func didStart() -> Bool {
        guard state == .starting else { return false }
        state = .running
        return true
    }

    mutating func stop() {
        state = .stopped
    }
}

/// Removes pauses from the recording's clock without stopping and rebuilding
/// the capture stream. Samples inside a pause are discarded; everything after
/// it moves back by exactly the time that was left out.
struct RecorderPauseTimeline {
    private struct Interval {
        let start: Double
        let end: Double
    }

    private var intervals: [Interval] = []
    private var pauseStart: Double?

    var isPaused: Bool { pauseStart != nil }

    @discardableResult
    mutating func pause(at time: Double) -> Bool {
        guard time.isFinite, pauseStart == nil else { return false }
        pauseStart = time
        return true
    }

    @discardableResult
    mutating func resume(at time: Double) -> Bool {
        guard time.isFinite, let start = pauseStart else { return false }
        intervals.append(Interval(start: start, end: max(start, time)))
        pauseStart = nil
        return true
    }

    /// Time on the finished recording. While a pause is open this stays fixed
    /// at the instant the pause began.
    func elapsed(since origin: Double, at time: Double) -> Double {
        guard origin.isFinite, time.isFinite, time > origin else { return 0 }
        return max(0, time - origin - excludedDuration(from: origin, to: time))
    }

    /// Maps a captured sample onto the compact recording timeline. An audio
    /// buffer that crosses a pause boundary is dropped whole, avoiding overlap
    /// with the first buffer after recording resumes.
    func sampleTime(start: Double, duration: Double, since origin: Double) -> Double? {
        guard start.isFinite, duration.isFinite, origin.isFinite, start >= origin else { return nil }
        let end = start + max(0, duration)
        guard !overlapsPause(from: start, to: end) else { return nil }
        return elapsed(since: origin, at: start)
    }

    /// Maps pointer and typing events. Events that happened while paused do
    /// not become edits, clicks or typing zooms later.
    func eventTime(_ time: Double, since origin: Double) -> Double? {
        guard time.isFinite, origin.isFinite,
              !overlapsPause(from: time, to: time)
        else { return nil }
        return elapsed(since: origin, at: time)
    }

    private func excludedDuration(from lower: Double, to upper: Double) -> Double {
        let closed = intervals.reduce(0.0) { total, interval in
            total + max(0, min(upper, interval.end) - max(lower, interval.start))
        }
        guard let pauseStart else { return closed }
        return closed + max(0, upper - max(lower, pauseStart))
    }

    private func overlapsPause(from start: Double, to end: Double) -> Bool {
        let isInstant = end <= start
        let overlaps: (Double, Double) -> Bool = { pauseStart, pauseEnd in
            if isInstant { return start >= pauseStart && start < pauseEnd }
            return start < pauseEnd && end > pauseStart
        }
        if intervals.contains(where: { overlaps($0.start, $0.end) }) { return true }
        guard let pauseStart else { return false }
        return isInstant ? start >= pauseStart : end > pauseStart
    }
}

/// One origin and pause state for the writer, event samplers and elapsed display.
/// It exists only for the lifetime of one recording. Starting a later source
/// must never rebase events against that source's startup time.
final class RecorderPauseClock {
    private let lock = NSLock()
    private var timeline = RecorderPauseTimeline()
    private var origin: Double?

    var isPaused: Bool { lock.withLock { timeline.isPaused } }

    @discardableResult
    func begin(at time: Double) -> Bool {
        lock.withLock {
            guard origin == nil, time.isFinite else { return false }
            origin = time
            return true
        }
    }

    @discardableResult
    func pause(at time: Double) -> Bool {
        lock.withLock { origin != nil && timeline.pause(at: time) }
    }

    @discardableResult
    func resume(at time: Double) -> Bool {
        lock.withLock { timeline.resume(at: time) }
    }

    func elapsed(at time: Double) -> Double {
        lock.withLock {
            guard let origin else { return 0 }
            return timeline.elapsed(since: origin, at: time)
        }
    }

    func sampleTime(start: Double, duration: Double) -> Double? {
        lock.withLock {
            guard let origin else { return nil }
            return timeline.sampleTime(start: start, duration: duration, since: origin)
        }
    }

    func eventTime(_ time: Double) -> Double? {
        lock.withLock {
            guard let origin, time >= origin else { return nil }
            return timeline.eventTime(time, since: origin)
        }
    }
}

/// Pure policy and geometry for the screen recorder: everything that can be
/// decided without a stream, a writer or a window, so it can be reasoned about
/// and tested on its own.
enum RecorderSupport {
    /// Only a new quit request can interrupt a stalled video. Count awake
    /// time from the first refusal, even if the Mac sleeps after Stop.
    static func shouldCancelVideoQuit(isFinishing: Bool, isAudioOnly: Bool?,
                                      deadline: inout SuspendingClock.Instant?,
                                      now: SuspendingClock.Instant = SuspendingClock.now) -> Bool {
        guard isFinishing, isAudioOnly == false else { return false }
        if let deadline { return now < deadline }
        deadline = now + .seconds(20)
        return true
    }

    static func pendingStartIsAuthorized(requestGeneration: Int,
                                         currentGeneration: Int,
                                         featureIsAvailable: Bool) -> Bool {
        featureIsAvailable && requestGeneration == currentGeneration
    }


    // MARK: - What is being recorded

    static func exceptedOwnWindowIDs(ownWindowIDs: Set<CGWindowID>,
                                     protectedWindowIDs: Set<CGWindowID>) -> Set<CGWindowID> {
        ownWindowIDs.subtracting(protectedWindowIDs)
    }

    /// The area a recording covers, resolved once when the person confirms it
    /// and never recomputed: a window that moves keeps recording the region it
    /// was picked in, which is what the pointer track and the zoom assume.
    struct Region: Equatable {
        let displayID: CGDirectDisplayID
        /// Set only when a window was clicked, so the stream can follow that
        /// window's own buffer instead of a slice of the display.
        let windowID: CGWindowID?
        /// Top-left origin, in the display's pixels, already even on both axes.
        let pixelRect: CGRect
        /// The same area in Cocoa global points, for anchoring panels to it.
        let anchorRect: CGRect
        /// Pixels per point of the source display.
        let scale: CGFloat

        var pixelSize: CGSize { pixelRect.size }
    }

    /// Video encoders reject or silently adjust odd dimensions, so the picked
    /// area is snapped before anything else sees it and the badge the person
    /// reads is the snapped number.
    static let minimumSide: CGFloat = 32

    static func evenSize(_ size: CGSize) -> CGSize {
        CGSize(width: evenSide(size.width), height: evenSide(size.height))
    }

    private static func evenSide(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return minimumSide }
        let rounded = max(minimumSide, value.rounded(.down))
        return rounded.truncatingRemainder(dividingBy: 2) == 0 ? rounded : rounded - 1
    }

    /// The picked rectangle in whole, even pixels, kept inside the display it
    /// came from. Shrinks rather than shifts when it would overflow, so the
    /// area never silently covers something the person did not choose.
    static func snappedPixelRect(_ rect: CGRect, in bounds: CGRect) -> CGRect {
        guard rect.width.isFinite, rect.height.isFinite,
              rect.origin.x.isFinite, rect.origin.y.isFinite
        else { return CGRect(origin: bounds.origin, size: evenSize(bounds.size)) }

        let clamped = rect.intersection(bounds).isNull ? bounds : rect.intersection(bounds)
        var origin = CGPoint(x: clamped.origin.x.rounded(.down),
                             y: clamped.origin.y.rounded(.down))
        var size = evenSize(clamped.size)
        if origin.x + size.width > bounds.maxX {
            origin.x = max(bounds.minX, (bounds.maxX - size.width).rounded(.down))
        }
        if origin.y + size.height > bounds.maxY {
            origin.y = max(bounds.minY, (bounds.maxY - size.height).rounded(.down))
        }
        size = evenSize(CGSize(width: min(size.width, bounds.maxX - origin.x),
                               height: min(size.height, bounds.maxY - origin.y)))
        return CGRect(origin: origin, size: size)
    }

    // MARK: - System audio source

    /// Whether the next recording writes the Mac's sound from the process
    /// tap rather than from the screen stream. A tap without its permission
    /// delivers silence, never an error, so only sound it actually heard
    /// earns trust, and a recording in which the stream heard sound the tap
    /// missed takes that trust away. A silent recording proves nothing.
    static func trustsSystemAudioTap(previously trusted: Bool,
                                     tapHeardSound: Bool,
                                     streamHeardSound: Bool) -> Bool {
        if tapHeardSound { return true }
        if streamHeardSound { return false }
        return trusted
    }

    /// How long an app's tap gets after its pipeline starts before the
    /// stream's sound counts against it.
    static let appTapSettling = CMTime(value: 1, timescale: 2)

    /// Whether sound the stream heard at `time`, on the host clock, counts
    /// against the tap. A tap of the whole Mac answers for all of it. An
    /// app's tap is built when the app first plays and made again as its
    /// processes change, so the stream can hear the app before the tap can:
    /// only sound from more than `appTapSettling` after `pipelineStart`, the
    /// host time its current pipeline started, counts, and none while it has
    /// no pipeline (0).
    static func streamSoundCountsAgainstTap(at time: CMTime,
                                            hearsOneApp: Bool,
                                            pipelineStart: UInt64) -> Bool {
        guard hearsOneApp else { return true }
        guard pipelineStart != 0, time.isNumeric else { return false }
        return time > CMClockMakeHostTimeFromSystemUnits(pipelineStart) + appTapSettling
    }

    /// The one app a recording hears: the owner of the recorded window, so
    /// the sound follows the picture. Nothing for a display or an area, and
    /// nothing for a window of this app, which plays the volume mixer's
    /// re-render of every other app.
    static func systemAudioApp(windowOwner: pid_t?, ownProcess: pid_t) -> pid_t? {
        guard let windowOwner, windowOwner > 0, windowOwner != ownProcess else { return nil }
        return windowOwner
    }

    /// Whether an app's tap is made again around its processes as they are
    /// now. Any app launching stirs the process list, so only a real change
    /// counts, and a list holding none of the app's processes keeps the tap
    /// it has, since nothing could be built from it.
    static func rebuildsAppTap<Process: Hashable>(tapped: Set<Process>, current: Set<Process>) -> Bool {
        !current.isEmpty && current != tapped
    }

    /// Turns the tap's interleaved samples back up by what its stereo mixdown
    /// took from an output with more than two channels. Sound that fills every
    /// channel of such an output, like a film in 5.1, can add up past full
    /// scale once restored, so the mixer's limiter keeps it inside rather than
    /// letting the file clip. Runs on the audio thread and allocates nothing.
    static func restoreTapLevel(_ samples: UnsafeMutablePointer<Float>, count: Int, channels: Int,
                                gain: Float, limiter: inout BoostLimiter, release: Float) {
        guard count > 0, channels > 0 else { return }
        var gain = gain
        vDSP_vsmul(samples, 1, &gain, samples, 1, vDSP_Length(count))
        limiter.process(samples, frames: count / channels, channels: channels, release: release)
    }

    // MARK: - Frame rate

    static let frameRates = [30, 60]

    static func sanitizedFrameRate(_ raw: Int) -> Int {
        frameRates.contains(raw) ? raw : 60
    }

    // MARK: - Quality

    enum ExportFormat: String, Codable, CaseIterable {
        case video, gif
    }

    /// What the person picks when saving a video, from the smallest file to
    /// the best picture. Saving waits on the encoder, so each preset is also
    /// a choice of how long it takes: High gives every frame the encoder's
    /// full care, Balanced asks it to put speed first, Fast does that for
    /// half of the frames and Small file for a quarter of the pixels. On an
    /// M4, a minute of a Retina recording made at 60 frames a second takes
    /// 43 s to save on High, 26 s on Balanced, 13 s on Fast and 9 s on Small
    /// file.
    enum Quality: String, CaseIterable {
        case small, fast, balanced, high

        var outputScale: CGFloat {
            switch self {
            case .small: return 0.5
            case .fast, .balanced, .high: return 1
            }
        }

        /// Video bits per pixel per frame, applied after spatial scaling.
        var bitsPerPixel: Double {
            switch self {
            case .small: return 0.05
            case .fast, .balanced: return 0.06
            case .high: return 0.09
            }
        }

        /// A long group of pictures pays off on a screen that mostly sits
        /// still; the high preset keeps it short so scrubbing stays snappy.
        var keyframeSeconds: Double {
            switch self {
            case .small, .fast, .balanced: return 10
            case .high: return 2
            }
        }

        /// Whether the encoder is asked to put speed before the picture.
        /// Only High waits for its full care.
        var prioritizesEncodingSpeed: Bool { self != .high }
    }

    static func sanitizedQuality(_ raw: String?) -> Quality {
        Quality(rawValue: raw ?? "") ?? .balanced
    }

    /// The most frames a second the Fast preset saves. Fewer frames, not
    /// fewer pixels, because text has to stay as sharp as it was recorded: a
    /// page of small code saved at three quarters of the size measured 28 dB
    /// against the full picture, and 39.6 dB at full size with half of the
    /// frames. Neither H.264 nor any other encoder request was faster.
    static let fastFrameRate = 30

    /// The rate a video is saved at from a recording captured at `captured`.
    /// Every preset keeps every frame except Fast, which saves no more than
    /// `fastFrameRate`: half of the frames of a 60 frames a second recording,
    /// in half of the time. A recording made at 30 already is that fast.
    static func exportFrameRate(captured: Int, quality: Quality) -> Int {
        quality == .fast ? min(fastFrameRate, captured) : captured
    }

    /// How many more bits each frame gets when a video is saved with fewer
    /// frames than were captured. The frames left are further apart, so each
    /// takes more to look the same. Half as many again keeps a page of code
    /// within 1 dB of Balanced and still makes the file a quarter smaller.
    static func exportBitScale(captured: Int, saved: Int) -> Double {
        saved < captured ? 1.5 : 1
    }

    /// The encoder ceiling for a given output size, floored so a tiny area
    /// still gets a usable stream and capped so a full Retina display cannot
    /// ask for more than the media engine sustains.
    static func averageBitRate(width: Int, height: Int, fps: Int, quality: Quality,
                               scale: Double = 1) -> Int {
        let pixels = Double(max(1, width)) * Double(max(1, height))
        let raw = pixels * Double(max(1, fps)) * quality.bitsPerPixel * scale
        return Int(min(max(raw, 800_000), 60_000_000).rounded())
    }

    /// The take is the master the editor works from, so it is encoded once at
    /// the top preset regardless of what the person picks for export.
    static let takeQuality: Quality = .high

    /// Output size for an export preset, always even.
    static func outputSize(source: CGSize, quality: Quality) -> CGSize {
        evenSize(CGSize(width: source.width * quality.outputScale,
                        height: source.height * quality.outputScale))
    }

    // MARK: - Canvas

    /// The shape of the finished picture. Original keeps the recording's own
    /// proportions; the others exist because a recording is usually going
    /// somewhere with a shape of its own.
    enum Aspect: String, CaseIterable {
        case original, wide, square, vertical

        var ratio: CGFloat? {
            switch self {
            case .original: return nil
            case .wide: return 16.0 / 9.0
            case .square: return 1
            case .vertical: return 9.0 / 16.0
            }
        }
    }

    static func sanitizedAspect(_ raw: String?) -> Aspect {
        Aspect(rawValue: raw ?? "") ?? .original
    }

    struct VideoGeometry: Equatable {
        let size: CGSize
        let transform: CGAffineTransform
    }

    /// Normalizes a movie track's orientation into a display-sized rectangle
    /// whose origin is zero. Screen recordings are already identity; imported
    /// portrait and rotated movies commonly are not.
    static func videoGeometry(naturalSize: CGSize,
                              preferredTransform: CGAffineTransform) -> VideoGeometry {
        guard naturalSize.width.isFinite, naturalSize.height.isFinite,
              naturalSize.width > 0, naturalSize.height > 0
        else { return VideoGeometry(size: .zero, transform: .identity) }
        let naturalRect = CGRect(origin: .zero, size: naturalSize)
        let displayed = naturalRect.applying(preferredTransform)
        guard displayed.width.isFinite, displayed.height.isFinite,
              displayed.width != 0, displayed.height != 0
        else { return VideoGeometry(size: .zero, transform: .identity) }
        var normalized = preferredTransform
        normalized.tx -= displayed.minX
        normalized.ty -= displayed.minY
        return VideoGeometry(
            size: evenSize(CGSize(width: abs(displayed.width), height: abs(displayed.height))),
            transform: normalized)
    }

    /// Nothing is ever encoded larger than this on its long edge: a background
    /// with a generous margin can otherwise ask for a picture much bigger than
    /// the recording it frames, for no visible gain.
    static let maximumCanvasEdge: CGFloat = 3840

    /// The whole picture, background included. With a background the canvas
    /// grows around the recording, so a margin never costs sharpness. Without
    /// one, choosing a shape crops the largest centred frame from the source.
    static func canvasSize(source: CGSize,
                           padding: Double,
                           aspect: Aspect,
                           cropsToAspect: Bool = false) -> CGSize {
        guard source.width > 0, source.height > 0 else { return evenSize(source) }
        let margin = min(0.35, max(0, padding))
        let inner = 1 - 2 * margin
        guard inner > 0.05 else { return evenSize(source) }
        var width = source.width / inner
        var height = source.height / inner
        if let ratio = aspect.ratio {
            if cropsToAspect {
                if width / height > ratio {
                    width = height * ratio
                } else {
                    height = width / ratio
                }
            } else {
                // A visible background grows the short side instead of
                // cutting away the recording it is meant to frame.
                if width / height < ratio {
                    width = height * ratio
                } else {
                    height = width / ratio
                }
            }
        }
        let longest = max(width, height)
        if longest > maximumCanvasEdge {
            let factor = maximumCanvasEdge / longest
            width *= factor
            height *= factor
        }
        return evenSize(CGSize(width: width, height: height))
    }

    /// Where the recording sits inside the canvas: centred and keeping its own
    /// proportions. A crop covers the canvas and lets the excess hang outside;
    /// a framed recording fits wholly inside its available area.
    static func cardRect(canvas: CGSize,
                         source: CGSize,
                         padding: Double,
                         fillsCanvas: Bool = false) -> CGRect {
        guard source.width > 0, source.height > 0, canvas.width > 0, canvas.height > 0
        else { return CGRect(origin: .zero, size: canvas) }
        let margin = min(0.35, max(0, padding))
        let available = CGSize(width: canvas.width * (1 - 2 * margin),
                               height: canvas.height * (1 - 2 * margin))
        let factors = (available.width / source.width, available.height / source.height)
        let factor = fillsCanvas ? max(factors.0, factors.1) : min(factors.0, factors.1)
        let size = CGSize(width: (source.width * factor).rounded(),
                          height: (source.height * factor).rounded())
        return CGRect(x: ((canvas.width - size.width) / 2).rounded(),
                      y: ((canvas.height - size.height) / 2).rounded(),
                      width: size.width,
                      height: size.height)
    }

    /// How round the recording's corners are, as a share of its short side.
    static func cardCorner(_ factor: Double, cardSize: CGSize) -> CGFloat {
        let clamped = min(1, max(0, factor))
        return (clamped * min(cardSize.width, cardSize.height) * 0.09).rounded()
    }

    static let pointerSizeRange: ClosedRange<Double> = 0.5...2.0
    static let zoomAmountRange: ClosedRange<Double> = 1.2...3.0
    static let audioGainRange: ClosedRange<Double> = 0...1

    static func sanitizedPointerSize(_ raw: Double) -> Double {
        guard raw.isFinite else { return 1 }
        return min(pointerSizeRange.upperBound, max(pointerSizeRange.lowerBound, raw))
    }

    static func sanitizedZoomAmount(_ raw: Double) -> Double {
        guard raw.isFinite else { return 1.8 }
        return min(zoomAmountRange.upperBound, max(zoomAmountRange.lowerBound, raw))
    }

    static func sanitizedAudioGain(_ raw: Double) -> Double {
        guard raw.isFinite else { return 1 }
        return min(audioGainRange.upperBound, max(audioGainRange.lowerBound, raw))
    }

    /// How coarse the mosaic under a blur is, in the recording's own pixels.
    /// Sized from the area rather than the picture: a strip drawn around one
    /// line of text gets blocks taller than its letters, which is what makes
    /// it unreadable, while a big area is not turned into four squares.
    /// Strengths below the default shrink the blocks under that size and can
    /// leave the text readable; a new blur starts at the default.
    static func blurBlockSize(for area: CGSize,
                              strength: Int = ScreenshotSupport.BlurStrength.defaultLevel) -> CGFloat {
        let side = min(area.width, area.height)
        let base: CGFloat = side.isFinite && side > 0 ? min(48, max(8, (side / 3).rounded())) : 8
        return max(2, (base * ScreenshotSupport.BlurStrength.blockFactor(for: strength)).rounded())
    }

    /// A point on the stage, turned into the recorded picture's own 0...1
    /// space with a top-left origin. The picture is letterboxed inside the
    /// stage, so the empty bands on either side come off first. Not clamped:
    /// the caller decides whether a point outside the picture means anything.
    static func unitPoint(at location: CGPoint,
                          in viewSize: CGSize,
                          sourceSize: CGSize) -> CGPoint? {
        guard sourceSize.width > 0, sourceSize.height > 0,
              viewSize.width > 0, viewSize.height > 0
        else { return nil }
        let fit = min(viewSize.width / sourceSize.width, viewSize.height / sourceSize.height)
        let shown = CGSize(width: sourceSize.width * fit, height: sourceSize.height * fit)
        let originX = (viewSize.width - shown.width) / 2
        let originY = (viewSize.height - shown.height) / 2
        return CGPoint(x: (location.x - originX) / shown.width,
                       y: (location.y - originY) / shown.height)
    }

    /// How big the drawn pointer is in the recording's own pixels. Tied to the
    /// height of the picture so it reads the same on a small area and on a
    /// whole Retina display, and multiplied by the size the person was
    /// actually using while recording.
    static func pointerPixelSize(sourceSize: CGSize, userScale: Double, systemScale: Double) -> CGFloat {
        let base = max(24, sourceSize.height * 0.028)
        return (base * CGFloat(sanitizedPointerSize(userScale)) * CGFloat(max(1, systemScale)))
            .rounded()
    }

    // MARK: - Elapsed time

    /// "0:07" while it is short, "1:02:03" once it passes an hour. Minutes
    /// never carry a leading zero at the head of the label, the way a player
    /// shows a position.
    static func elapsedLabel(seconds: Int) -> String {
        let total = max(0, seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    // MARK: - Takes

    /// A recording is a small folder, not a file: the master, the pointer
    /// track and the edit live together so an edit can always be redone from
    /// the original pixels instead of from an already rendered result.
    static let takeVideoName = "take.mov"
    static let takePointerName = "pointer.bin"
    static let takeTypingName = "typing.json"
    static let takeWindowMaskName = "window-mask.png"
    static let takeEditName = "edit.json"
    static let takeFolderPrefix = "Take-"

    /// White where a recorded window draws, black in the rounded corners it
    /// leaves transparent. The master fills those corners with black, so a
    /// backdrop can only show through them by this shape. Partly transparent
    /// pixels count three times over: a translucent sidebar is already
    /// flattened in the master and stays inside the window, while the corner's
    /// antialiased edge keeps most of its softness.
    static func windowMask(fromAlphaOf image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
              let space = CGColorSpace(name: CGColorSpace.linearGray),
              let rgba = CGColorSpace(name: CGColorSpace.sRGB),
              let alpha = CGContext(data: nil, width: width, height: height,
                                    bitsPerComponent: 8, bytesPerRow: 0, space: rgba,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gray = CGContext(data: nil, width: width, height: height,
                                   bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                   bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let alphaData = alpha.data, let grayData = gray.data else { return nil }
        alpha.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let from = alphaData.assumingMemoryBound(to: UInt8.self)
        let to = grayData.assumingMemoryBound(to: UInt8.self)
        for row in 0..<height {
            let source = row * alpha.bytesPerRow
            let target = row * gray.bytesPerRow
            for column in 0..<width {
                to[target + column] = UInt8(min(255, Int(from[source + column * 4 + 3]) * 3))
            }
        }
        return gray.makeImage()
    }

    @discardableResult
    static func writeWindowMask(_ mask: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString,
                                                                1, nil) else { return false }
        CGImageDestinationAddImage(destination, mask, nil)
        return CGImageDestinationFinalize(destination)
    }

    static func loadWindowMask(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func takeFolderName(id: UUID) -> String {
        takeFolderPrefix + id.uuidString
    }

    static func takeID(fromFolderName name: String) -> UUID? {
        guard name.hasPrefix(takeFolderPrefix) else { return nil }
        return UUID(uuidString: String(name.dropFirst(takeFolderPrefix.count)))
    }

    /// A recording only lives in its folder while its editor is open: closing
    /// the editor takes it with it, saved or not, so nothing invisible ever
    /// piles up. The only thing this sweep ever finds is a folder left behind
    /// by a crash or a quit. Age alone cannot tell the two apart, so the
    /// recordings that still have an editor are filtered out before this is
    /// asked anything; what reaches here is only what nobody owns.
    static let orphanMaxAge: TimeInterval = 24 * 3600
    /// A folder with no master yet is a recording that is still being written,
    /// or one that died before writing a single frame.
    static let unwrittenMaxAge: TimeInterval = 3600

    static func orphanTakeIDs(_ takes: [(id: UUID, finishedAt: Date?, createdAt: Date?)],
                              now: Date) -> [UUID] {
        takes.compactMap { take in
            if let finishedAt = take.finishedAt {
                return now.timeIntervalSince(finishedAt) > orphanMaxAge ? take.id : nil
            }
            guard let createdAt = take.createdAt else { return nil }
            return now.timeIntervalSince(createdAt) > unwrittenMaxAge ? take.id : nil
        }
    }

    // MARK: - Finished file

    /// Where an export is written before it takes the destination's place.
    /// Save as can be pointed at a file that already exists, and that file has
    /// to survive an export that is cancelled or fails halfway: it is only
    /// replaced by a finished one. A hidden sibling of the destination, so
    /// putting it in place afterwards is a rename on the same volume and not a
    /// second copy of the whole recording, and it carries the destination's
    /// own extension, so nothing on the way writes a file of one kind under
    /// the name of another.
    static func stagingURL(for destination: URL) -> URL {
        let name = ".vorssaint-partial-\(UUID().uuidString)"
        let staged = destination.deletingLastPathComponent().appendingPathComponent(name)
        return destination.pathExtension.isEmpty
            ? staged
            : staged.appendingPathExtension(destination.pathExtension)
    }

    /// Puts the finished file where the person asked for it, replacing what
    /// was there in a single step. False means nothing was moved and whatever
    /// was at the destination is still there, untouched.
    static func commitExport(from staged: URL, to destination: URL) -> Bool {
        let manager = FileManager.default
        do {
            if manager.fileExists(atPath: destination.path) {
                _ = try manager.replaceItemAt(destination, withItemAt: staged)
            } else {
                try manager.moveItem(at: staged, to: destination)
            }
            return true
        } catch {
            return false
        }
    }

    // MARK: - Trim

    /// The kept part of a recording, in seconds. Always inside the recording
    /// and never shorter than a moment, so an accidental drag of both handles
    /// onto each other cannot produce an empty file.
    struct Trim: Equatable {
        var start: Double
        var end: Double

        var duration: Double { max(0, end - start) }
    }

    static let minimumTrimSeconds: Double = 0.2

    static func sanitizedTrim(start: Double, end: Double, duration: Double) -> Trim {
        guard duration > 0, duration.isFinite else { return Trim(start: 0, end: 0) }
        let floorEnd = end.isFinite && end > 0 ? min(end, duration) : duration
        let cappedStart = start.isFinite ? max(0, min(start, duration)) : 0
        let span = min(minimumTrimSeconds, duration)
        if floorEnd - cappedStart < span {
            // Whichever handle was dragged too far gives way, never the
            // recording: the result is always a clip you can actually play.
            let clampedStart = min(cappedStart, duration - span)
            return Trim(start: max(0, clampedStart), end: max(0, clampedStart) + span)
        }
        return Trim(start: cappedStart, end: floorEnd)
    }

    // MARK: - Filmstrip

    /// Evenly spaced sample times across the recording, one per thumbnail,
    /// taken at the middle of each slot so the strip reads as the film rather
    /// than as the two ends.
    static func filmstripTimes(duration: Double, count: Int) -> [Double] {
        guard duration > 0, count > 0 else { return [] }
        return (0..<count).map { index in
            (Double(index) + 0.5) / Double(count) * duration
        }
    }

    // MARK: - GIF

    /// GIF frames are encoded a chunk at a time, so the picture size and the
    /// chunk length bound the memory an export needs, whatever its length.
    enum GIFSize: String, CaseIterable {
        case small, medium, large

        var longEdge: CGFloat {
            switch self {
            case .small: return 420
            case .medium: return 600
            case .large: return 800
            }
        }
    }

    static func sanitizedGIFSize(_ raw: String?) -> GIFSize {
        GIFSize(rawValue: raw ?? "") ?? .medium
    }

    static let gifFrameRates = [8, 12, 15]

    static func sanitizedGIFFrameRate(_ raw: Int) -> Int {
        (1...50).contains(raw) ? raw : 12
    }

    static func gifFrameCount(duration: Double, fps: Int) -> Int {
        guard duration.isFinite, duration > 0, fps > 0 else { return 0 }
        let count = (duration * Double(fps)).rounded(.down)
        guard count.isFinite, count < Double(Int.max) else { return 0 }
        return max(1, Int(count))
    }

    /// Raise both axes uniformly when the requested scale is too small for
    /// the GIF encoder, preserving the source aspect before even rounding.
    static func gifOutputSize(source: CGSize, scalePercent: Int) -> CGSize {
        let requested = CGFloat(min(100, max(1, scalePercent))) / 100
        let shortest = min(source.width, source.height)
        guard shortest.isFinite, shortest > 0 else { return evenSize(source) }
        let scale = min(1, max(requested, minimumSide / shortest))
        return evenSize(CGSize(width: source.width * scale, height: source.height * scale))
    }

    static func gifOutputSize(source: CGSize, size: GIFSize) -> CGSize {
        let longest = max(source.width, source.height)
        guard longest > 0 else { return CGSize(width: size.longEdge, height: size.longEdge) }
        let factor = min(1, size.longEdge / longest)
        return evenSize(CGSize(width: source.width * factor, height: source.height * factor))
    }

    // MARK: - Disk

    /// Refusing to start is a much better failure than filling the disk mid
    /// recording, so both ends are guarded: a floor to begin at all, and a
    /// lower floor that stops a recording already running.
    static let minimumFreeBytesToStart: Int64 = 2_000_000_000
    static let minimumFreeBytesToContinue: Int64 = 500_000_000

    static func canStart(freeBytes: Int64) -> Bool {
        freeBytes >= minimumFreeBytesToStart
    }

    static func shouldStopForDisk(freeBytes: Int64) -> Bool {
        freeBytes < minimumFreeBytesToContinue
    }

    /// Rough size of one second of master, used only to tell the person what
    /// a long recording will cost before they start one.
    static func estimatedBytesPerSecond(pixelSize: CGSize, fps: Int) -> Int64 {
        let bits = averageBitRate(width: Int(pixelSize.width),
                                  height: Int(pixelSize.height),
                                  fps: fps,
                                  quality: takeQuality)
        return Int64(Double(bits) / 8)
    }
}
