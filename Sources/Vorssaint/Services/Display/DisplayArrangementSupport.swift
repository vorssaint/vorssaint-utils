// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

/// Geometry for arranging displays, in the global display space: points, y
/// growing downwards, the main display at the origin.
enum DisplayArrangementSupport {
    /// Edge two neighbours keep in common, so the pointer can still cross.
    static let minimumSharedEdge: CGFloat = 100

    /// Where a display dropped at `moved` lands: against the nearest free side
    /// of another display, lined up with its edges or centre when within
    /// `alignment` points of them.
    static func snappedOrigin(of moved: CGRect, among others: [CGRect], alignment: CGFloat) -> CGPoint {
        var best: (origin: CGPoint, distance: CGFloat)?
        for other in others {
            let y = alongEdge(moved.minY, length: moved.height,
                              start: other.minY, otherLength: other.height, alignment: alignment)
            let x = alongEdge(moved.minX, length: moved.width,
                              start: other.minX, otherLength: other.width, alignment: alignment)
            let candidates = [CGPoint(x: other.minX - moved.width, y: y),
                              CGPoint(x: other.maxX, y: y),
                              CGPoint(x: x, y: other.minY - moved.height),
                              CGPoint(x: x, y: other.maxY)]
            for origin in candidates {
                let frame = CGRect(origin: origin, size: moved.size)
                guard !others.contains(where: { overlaps($0, frame) }) else { continue }
                let distance = hypot(origin.x - moved.minX, origin.y - moved.minY)
                if best == nil || distance < best!.distance { best = (origin, distance) }
            }
        }
        return best?.origin ?? moved.origin
    }

    /// Origins for every display after the one at `main` becomes the main
    /// display, keeping their positions relative to each other.
    static func origins<ID: Hashable>(_ frames: [ID: CGRect], main: ID) -> [ID: CGPoint] {
        let anchor = frames[main]?.origin ?? .zero
        return frames.mapValues {
            CGPoint(x: ($0.minX - anchor.x).rounded(), y: ($0.minY - anchor.y).rounded())
        }
    }

    private static func alongEdge(_ position: CGFloat, length: CGFloat, start: CGFloat,
                                  otherLength: CGFloat, alignment: CGFloat) -> CGFloat {
        let shared = min(minimumSharedEdge, length, otherLength)
        let clamped = min(max(position, start - length + shared), start + otherLength - shared)
        let stops = [start, start + (otherLength - length) / 2, start + otherLength - length]
        let nearest = stops.min { abs($0 - clamped) < abs($1 - clamped) }!
        return (abs(nearest - clamped) <= alignment ? nearest : clamped).rounded()
    }

    private static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let common = a.intersection(b)
        return !common.isNull && common.width > 0.5 && common.height > 0.5
    }
}
