// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The decisions behind changing what a capture becomes and how the editor
/// shows it: resizing it, making a before and after animation of it,
/// zooming to a part of it and printing it. Pure geometry and encoding, so each rule is
/// testable without a window.
enum ScreenshotOutputSupport {
    // MARK: - Resize

    /// Neither side may end up below this or above the largest bitmap the
    /// renderer is asked to draw.
    static let resizeSideLimits: ClosedRange<CGFloat> = 8...16_384

    /// The new pixel size for a typed width or height, keeping the capture's
    /// proportions. The typed side is kept exactly and the other follows as
    /// its field shows it. Nil when nothing usable was typed, when the size
    /// would not change, or when either side would leave the limits.
    static func resizedSize(original: CGSize, width: Int? = nil, height: Int? = nil) -> CGSize? {
        guard original.width > 0, original.height > 0 else { return nil }
        let size: CGSize
        if let width, width > 0 {
            size = CGSize(width: CGFloat(width),
                          height: CGFloat(proportionalSide(width, of: original.width, other: original.height)))
        } else if let height, height > 0 {
            size = CGSize(width: CGFloat(proportionalSide(height, of: original.height, other: original.width)),
                          height: CGFloat(height))
        } else {
            return nil
        }
        return checked(size, original: original)
    }

    static func resizedSize(original: CGSize, percent: Int) -> CGSize? {
        guard percent > 0 else { return nil }
        return resizedSize(original: original, factor: CGFloat(percent) / 100)
    }

    private static func resizedSize(original: CGSize, factor: CGFloat) -> CGSize? {
        guard factor.isFinite, factor > 0 else { return nil }
        let size = CGSize(width: max(1, (original.width * factor).rounded()),
                          height: max(1, (original.height * factor).rounded()))
        return checked(size, original: original)
    }

    private static func checked(_ size: CGSize, original: CGSize) -> CGSize? {
        guard size != original,
              resizeSideLimits.contains(size.width), resizeSideLimits.contains(size.height)
        else { return nil }
        return size
    }

    /// The other side of a typed one, for the field that follows along.
    static func proportionalSide(_ typed: Int, of original: CGFloat, other: CGFloat) -> Int {
        guard original > 0 else { return 0 }
        return max(1, Int((CGFloat(typed) * other / original).rounded()))
    }

    /// The resize fields as typed. The side typed last, or the percentage
    /// picked last, decides the size; the other field only follows it, so
    /// what is applied is what the fields show, and an emptied field
    /// leaves nothing to apply.
    struct ResizeFields: Equatable {
        enum Source: Equatable {
            case width, height, percent(Int)
        }

        let original: CGSize
        private(set) var width: String
        private(set) var height: String
        private(set) var source = Source.width

        init(original: CGSize) {
            self.original = original
            width = String(Int(original.width))
            height = String(Int(original.height))
        }

        mutating func typeWidth(_ text: String) {
            width = Self.digits(text)
            source = .width
            if let typed = Int(width), typed > 0 {
                height = String(proportionalSide(typed, of: original.width, other: original.height))
            }
        }

        mutating func typeHeight(_ text: String) {
            height = Self.digits(text)
            source = .height
            if let typed = Int(height), typed > 0 {
                width = String(proportionalSide(typed, of: original.height, other: original.width))
            }
        }

        mutating func choosePercent(_ percent: Int) {
            guard let size = resizedSize(original: original, percent: percent) else { return }
            width = String(Int(size.width))
            height = String(Int(size.height))
            source = .percent(percent)
        }

        /// The size to apply, or nil while the deciding field holds nothing
        /// usable.
        var target: CGSize? {
            switch source {
            case .width:
                guard let typed = Int(width) else { return nil }
                return resizedSize(original: original, width: typed)
            case .height:
                guard let typed = Int(height) else { return nil }
                return resizedSize(original: original, height: typed)
            case .percent(let percent):
                return resizedSize(original: original, percent: percent)
            }
        }

        private static func digits(_ text: String) -> String {
            String(text.filter(\.isNumber).prefix(5))
        }
    }

    // MARK: - Zoom

    /// The zoom (view points per image pixel) that shows `rect` whole inside
    /// `viewport` with `margin` around it.
    static func zoomToFit(_ rect: CGRect, viewport: CGSize, margin: CGFloat,
                          range: ClosedRange<CGFloat>) -> CGFloat? {
        guard rect.width > 0, rect.height > 0 else { return nil }
        let width = max(viewport.width - margin * 2, 1)
        let height = max(viewport.height - margin * 2, 1)
        let zoom = min(width / rect.width, height / rect.height)
        guard zoom.isFinite else { return nil }
        return min(max(zoom, range.lowerBound), range.upperBound)
    }

    /// A centering that waits for the canvas to lay out at the zoom it was
    /// worked out for. Until then the canvas still has its old size, and
    /// centering on it would land the area somewhere else.
    struct PendingCenter: Equatable {
        /// In canvas points from the top left, at `zoom`.
        let target: CGRect
        let zoom: CGFloat
        /// The size the scrolled canvas takes at `zoom`.
        let canvasSize: CGSize

        func matches(_ size: CGSize) -> Bool {
            abs(size.width - canvasSize.width) < 1 && abs(size.height - canvasSize.height) < 1
        }
    }

    /// A drag that moves the canvas: the right button, or the left one with
    /// Space held, pressed on the canvas. It belongs to that press until its
    /// release, so a drag that starts on a field, the inspector or the
    /// toolbar stays theirs, and one that leaves the canvas keeps panning.
    struct CanvasPan: Equatable {
        enum Button: Equatable {
            case left, right
        }

        private(set) var button: Button?

        /// Whether this press starts a pan. A press of the other button
        /// during a pan leaves that pan alone.
        @discardableResult
        mutating func press(_ button: Button, onCanvas: Bool, spaceHeld: Bool) -> Bool {
            if let current = self.button, current != button { return false }
            self.button = onCanvas && (button == .right || spaceHeld) ? button : nil
            return self.button != nil
        }

        /// Whether a drag of `button` moves the canvas.
        func pans(_ button: Button) -> Bool {
            self.button == button
        }

        mutating func release(_ button: Button) {
            if self.button == button { self.button = nil }
        }
    }

    /// Where a scroll view's visible area starts so `target` (content points)
    /// sits in its middle, kept within the scrollable range.
    static func scrollOrigin(centering target: CGRect, viewport: CGSize, content: CGSize) -> CGPoint {
        func clamped(_ value: CGFloat, _ limit: CGFloat) -> CGFloat {
            min(max(value, 0), max(limit, 0))
        }
        return CGPoint(x: clamped(target.midX - viewport.width / 2, content.width - viewport.width),
                       y: clamped(target.midY - viewport.height / 2, content.height - viewport.height))
    }

    // MARK: - Before and after

    /// The two frames of a comparison: the capture without the pasted images,
    /// then with them at full strength. A pasted image is often made see
    /// through only to line it up, which is not how it should end up.
    static func comparisonFrames(_ annotations: [ScreenshotSupport.Annotation])
        -> (before: [ScreenshotSupport.Annotation], after: [ScreenshotSupport.Annotation])? {
        guard annotations.contains(where: { $0.tool == .image }) else { return nil }
        let before = annotations.filter { $0.tool != .image }
        let after = annotations.map { annotation -> ScreenshotSupport.Annotation in
            guard annotation.tool == .image else { return annotation }
            var opaque = annotation
            opaque.opacity = 1
            return opaque
        }
        return (before, after)
    }

    /// Seconds each frame of the comparison stays up.
    static let comparisonFrameDelay = 1.0

    /// An endlessly looping animated GIF of `frames`.
    static func gifData(frames: [CGImage], delay: Double = comparisonFrameDelay) -> Data? {
        guard !frames.isEmpty else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.gif.identifier as CFString, frames.count, nil)
        else { return nil }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)
        let frameProperties = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay,
                kCGImagePropertyGIFUnclampedDelayTime: delay,
            ],
        ] as CFDictionary
        for frame in frames {
            CGImageDestinationAddImage(destination, frame, frameProperties)
        }
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    // MARK: - Printing

    /// A wide capture prints across a landscape page.
    static func printsLandscape(_ size: CGSize) -> Bool {
        size.width > size.height
    }
}
