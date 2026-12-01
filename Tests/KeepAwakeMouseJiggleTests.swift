// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Exercises the production takeover test the mouse jiggle's sweep consults on
/// every frame, with the cursor position supplied instead of read.
///
/// The point of these cases is the asymmetry the fix depends on: the cursor
/// trailing behind the moves we posted is our own lag and must not abandon the
/// sweep, while a cursor pushed off the swept line, ahead of our progress, or
/// back below ground it has already covered, is a hand on the mouse and must.
enum KeepAwakeMouseJiggleTests {
    private typealias Service = KeepAwakeLidSleepContract.Service

    static func run(expect: (Bool, String) -> Void) {
        // A long diagonal sweep, the shape the jiggle actually draws.
        let start = CGPoint(x: 100, y: 200)
        let end = CGPoint(x: 1300, y: 900)
        func onPath(_ t: CGFloat, offsetBy dx: CGFloat = 0, _ dy: CGFloat = 0) -> CGPoint {
            CGPoint(x: start.x + (end.x - start.x) * t + dx,
                    y: start.y + (end.y - start.y) * t + dy)
        }
        // Most cases are a single snapshot early in a sweep, so a fresh
        // high-water mark at the sweep's own start (its production initial
        // value) is the right baseline for each of them.
        func leftSweep(_ current: CGPoint, posted: CGFloat) -> Bool {
            var watermark: CGFloat = 0
            return Service.pointer(current, leftSweepFrom: start, to: end, postedProgress: posted,
                                   maxObservedProgress: &watermark)
        }

        // Our own lag. At sweep speed, successive frames are tens of points
        // apart, so a cursor that has not caught up yet sits far from the last
        // point posted — and that must not read as input.
        expect(!leftSweep(onPath(0.46), posted: 0.5),
               "a cursor one frame behind the sweep keeps jiggling")
        expect(!leftSweep(onPath(0.3), posted: 0.5),
               "a cursor several frames behind the sweep keeps jiggling")
        expect(!leftSweep(onPath(0.5), posted: 0.5),
               "a cursor exactly where the sweep put it keeps jiggling")
        expect(!leftSweep(start, posted: 0.5),
               "a cursor that has not moved at all keeps jiggling")
        expect(!leftSweep(onPath(0.46, offsetBy: 0.28, -0.49), posted: 0.5),
               "sub-point rounding on a scaled display keeps jiggling")

        // A hand on the mouse. Any of these has to end the sweep where it
        // stands rather than fight the pointer.
        expect(leftSweep(onPath(0.46, offsetBy: -3.4, 5.9), posted: 0.5),
               "a small nudge off the swept line gives the pointer up")
        expect(leftSweep(onPath(0.46, offsetBy: -11.4, 19.6), posted: 0.5),
               "a push off the swept line gives the pointer up")
        expect(leftSweep(onPath(0.7), posted: 0.5),
               "a cursor ahead of the posted progress gives the pointer up")
        expect(leftSweep(onPath(-0.05), posted: 0.5),
               "a cursor pushed back past the start gives the pointer up")
        expect(leftSweep(CGPoint(x: 900, y: 250), posted: 0.5),
               "a cursor somewhere else entirely gives the pointer up")

        // The high-water mark, not just the sweep's starting point, is what a
        // backward move is judged against: lag never un-covers ground, so a
        // hand pulling the pointer back below ground it has already reached
        // has to give it up even while that ground still trails what the
        // sweep has posted — the exact case a plain `postedProgress` check
        // misses, since the pulled-back point still looks like unarrived lag
        // relative to the post.
        var watermark: CGFloat = 0
        expect(!Service.pointer(onPath(0.2), leftSweepFrom: start, to: end, postedProgress: 0.25,
                                maxObservedProgress: &watermark),
               "the pointer catching up to an early post keeps jiggling")
        expect(watermark == 0.2, "the high-water mark follows ground the pointer actually covered")
        expect(!Service.pointer(onPath(0.6), leftSweepFrom: start, to: end, postedProgress: 0.65,
                                maxObservedProgress: &watermark),
               "the pointer catching up further keeps jiggling")
        expect(watermark == 0.6, "the high-water mark advances with the pointer")
        expect(Service.pointer(onPath(0.3), leftSweepFrom: start, to: end, postedProgress: 0.8,
                               maxObservedProgress: &watermark),
               """
               pulling the pointer back below ground already covered gives it \
               up, even though it still trails the latest post
               """)
        expect(watermark == 0.6,
               "a takeover never advances the high-water mark it was judged against")

        // A short hop, where the tolerance is a larger share of the path.
        let hop = CGPoint(x: 160, y: 200)
        var hopWatermark: CGFloat = 0
        expect(!Service.pointer(CGPoint(x: 120, y: 200), leftSweepFrom: start, to: hop,
                                postedProgress: 0.8, maxObservedProgress: &hopWatermark),
               "a lagging cursor on a short hop keeps jiggling")
        var hopWatermark2: CGFloat = 0
        expect(Service.pointer(CGPoint(x: 120, y: 210), leftSweepFrom: start, to: hop,
                               postedProgress: 0.8, maxObservedProgress: &hopWatermark2),
               "a nudge off a short hop gives the pointer up")

        // The pause at the far point, where the sweep has stopped and the
        // cursor has had time to settle: here a plain position check holds.
        let target = CGPoint(x: 1300, y: 900)
        func drifted(_ current: CGPoint) -> Bool {
            Service.pointerDrifted(current, from: target)
        }
        expect(!drifted(target), "a pointer resting on the far point still glides back")
        expect(!drifted(CGPoint(x: 1302, y: 901)),
               "a pointer within tolerance of the far point still glides back")
        expect(drifted(CGPoint(x: 1330, y: 900)),
               "a pointer moved during the pause is left where the user put it")
        expect(drifted(CGPoint(x: 100, y: 200)),
               "a sweep whose moves never landed does not glide back")
    }
}
