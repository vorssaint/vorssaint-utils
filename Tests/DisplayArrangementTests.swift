// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The arrangement editor's geometry: where a dragged display may land, and
/// when a draft still describes the displays macOS has.
enum DisplayArrangementTests {
    static func run(_ suite: TestSuite) {
        let main = ArrangedDisplay(id: 1, name: "Built-in", frame: CGRect(x: 0, y: 0, width: 1512, height: 982), isMain: true)
        let external = ArrangedDisplay(id: 2, name: "External", frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440), isMain: false)
        let pair = DisplayArrangement(displays: [main, external])

        func touches(_ a: CGRect, _ b: CGRect) -> Bool {
            let sideBySide = (a.maxX == b.minX || b.maxX == a.minX) && a.minY < b.maxY && b.minY < a.maxY
            let stacked = (a.maxY == b.minY || b.maxY == a.minY) && a.minX < b.maxX && b.minX < a.maxX
            return sideBySide || stacked
        }

        var moved = pair
        moved.move(2, toward: CGPoint(x: -2600, y: 100))
        suite.expect(moved.display(2)?.frame.origin == CGPoint(x: -2560, y: 100),
                     "a display dropped left of the main display sits against its left edge")

        moved = pair
        moved.move(2, toward: CGPoint(x: 200, y: 1100))
        suite.expect(moved.display(2)?.frame.origin == CGPoint(x: 200, y: 982),
                     "a display dropped below the main display sits against its bottom edge")

        moved = pair
        moved.move(2, toward: CGPoint(x: 500, y: 300))
        let landed = moved.display(2)?.frame ?? .zero
        suite.expect(!DisplayArrangement.overlaps(landed, main.frame) && touches(landed, main.frame),
                     "a display dropped over the main display moves out to touch it without overlapping")

        moved = pair
        moved.move(2, toward: CGPoint(x: 9000, y: 9000))
        suite.expect(touches(moved.display(2)?.frame ?? .zero, main.frame),
                     "a display dropped far away stays attached to another display")

        moved = pair
        moved.move(2, toward: CGPoint(x: 1600, y: -1500))
        let corner = moved.display(2)?.frame ?? .zero
        suite.expect(touches(corner, main.frame), "a display never meets another at a corner alone")

        moved = pair
        moved.move(2, toward: CGPoint(x: 1512, y: 5), snapDistance: 8)
        suite.expect(moved.display(2)?.frame.minY == 0, "an edge within reach aligns with its neighbor's")
        moved = pair
        moved.move(2, toward: CGPoint(x: 1512, y: 30), snapDistance: 8)
        suite.expect(moved.display(2)?.frame.minY == 30, "an edge out of reach stays where it was dropped")

        moved = pair
        moved.move(1, toward: CGPoint(x: 400, y: 400))
        suite.expect(moved == pair, "the main display does not move")

        let third = ArrangedDisplay(id: 3, name: "Side", frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), isMain: false)
        var trio = DisplayArrangement(displays: [main, external, third])
        trio.move(3, toward: CGPoint(x: 1600, y: 200))
        let side = trio.display(3)?.frame ?? .zero
        suite.expect(trio.displays.filter { $0.id != 3 }.allSatisfy { !DisplayArrangement.overlaps($0.frame, side) }
                     && trio.displays.contains { $0.id != 3 && touches($0.frame, side) },
                     "with three displays a moved one overlaps neither of the others")
        suite.expect(trio.display(2) == external, "moving one display leaves the others where they were")

        moved = pair
        moved.move(2, toward: CGPoint(x: 1512.6, y: 10.4))
        let origin = moved.display(2)?.frame.origin ?? .zero
        suite.expect(origin.x == origin.x.rounded() && origin.y == origin.y.rounded(),
                     "positions are whole points, as macOS takes them")

        suite.expect(pair.availability == .available
                     && DisplayArrangement(displays: [main]).availability == .singleDisplay
                     && DisplayArrangement(displays: [main, external], mirrored: true).availability == .mirrored,
                     "the editor says why it cannot arrange one display or a mirror set")

        moved = pair
        moved.move(2, toward: CGPoint(x: -2560, y: 0))
        suite.expect(moved.hasSameDisplays(as: pair) && !moved.matches(pair) && pair.matches(pair),
                     "a moved draft still describes the same displays")
        let unplugged = DisplayArrangement(displays: [main])
        let resized = DisplayArrangement(displays: [main, ArrangedDisplay(id: 2, name: "External",
            frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), isMain: false)])
        let swapped = DisplayArrangement(displays: [main, ArrangedDisplay(id: 4, name: "Other",
            frame: external.frame, isMain: false)])
        suite.expect(!unplugged.hasSameDisplays(as: pair) && !resized.hasSameDisplays(as: pair)
                     && !swapped.hasSameDisplays(as: pair),
                     "a draft is stale once a display is removed, replaced or changes resolution")

        suite.expect(pair.side(of: 2) == .right && pair.side(of: 1) == nil,
                     "a secondary display reports the side of the main display it sits against")
        for side in DisplaySide.allCases {
            var placed = pair
            placed.place(2, side)
            let frame = placed.display(2)?.frame ?? .zero
            suite.expect(placed.side(of: 2) == side && touches(frame, main.frame)
                         && !DisplayArrangement.overlaps(frame, main.frame),
                         "a placement button puts the display against the \(side) side of the main display")
        }
        do {
            var placed = pair
            placed.place(2, .below)
            let frame = placed.display(2)?.frame ?? .zero
            suite.expect(abs(frame.midX - main.frame.midX) < 1, "a placed display is centered along its side")
            let before = placed
            placed.place(2, .below)
            suite.expect(placed == before, "placing a display on the side it is on leaves it there")
        }

        suite.expect(DisplaySide.allCases.allSatisfy { side in
            var placed = pair
            placed.place(2, side)
            return pair.reach(of: 2).contains(placed.display(2)?.frame ?? .null)
        }, "a dragged display can reach every place beside the others")

        // Three displays as a desk has them. The placement buttons put the
        // selected display against the main one and the others make way, as
        // a row of displays would.
        let center = ArrangedDisplay(id: 10, name: "Main", frame: CGRect(x: 0, y: 0, width: 2560, height: 1440), isMain: true)
        let laptop = ArrangedDisplay(id: 11, name: "Laptop", frame: CGRect(x: 2560, y: 229, width: 1512, height: 982),
                                     isMain: false, isBuiltIn: true)
        let left = ArrangedDisplay(id: 12, name: "Left", frame: CGRect(x: -2560, y: 0, width: 2560, height: 1440), isMain: false)
        let desk = DisplayArrangement(displays: [center, laptop, left])
        suite.expect(desk.side(of: 11) == .right && desk.side(of: 12) == .left,
                     "with three displays each reports the side of the main display it touches")
        let beyond = ArrangedDisplay(id: 12, name: "Beyond", frame: CGRect(x: 4072, y: 0, width: 2560, height: 1440), isMain: false)
        let row = DisplayArrangement(displays: [center, laptop, beyond])
        suite.expect(row.side(of: 12) == nil, "a display touching only another secondary one is against no side")
        var reordered = row
        reordered.place(11, .left)
        suite.expect(reordered.display(11)?.frame.origin == CGPoint(x: -1512, y: 229)
                     && reordered.display(12)?.frame.origin == CGPoint(x: 2560, y: 0) && reordered.isValid,
                     "Left on the laptop in main, laptop, monitor gives laptop, main, monitor")
        var lifted = row
        lifted.place(11, .above)
        suite.expect(lifted.side(of: 11) == .above && lifted.display(12)?.frame.origin == CGPoint(x: 2560, y: 0)
                     && lifted.isValid,
                     "Above on the laptop puts it over the main display and the monitor beside the main one")
        var pushed = row
        pushed.place(12, .right)
        suite.expect(pushed.display(12)?.frame.origin == CGPoint(x: 2560, y: 0)
                     && pushed.display(11)?.frame.origin == CGPoint(x: 5120, y: 229) && pushed.isValid,
                     "a display placed where another sits pushes that one outward")
        var joined = desk
        joined.place(11, .left)
        suite.expect(joined.display(11)?.frame.origin == CGPoint(x: -1512, y: 229)
                     && joined.display(12)?.frame.origin == CGPoint(x: -4072, y: 0) && joined.isValid,
                     "Left on the laptop beside a left monitor goes between it and the main display")
        suite.expect(DisplaySide.allCases.allSatisfy { side in
            ([11, 12] as [CGDirectDisplayID]).allSatisfy { id in
                var placed = desk
                placed.place(id, side)
                return placed.isValid && placed.side(of: id) == side
            }
        }, "every placement button on three displays ends against that side with no gap or overlap")
        var dragged = desk
        dragged.move(11, toward: CGPoint(x: -4072, y: 229))
        suite.expect(dragged.display(11)?.frame.origin == CGPoint(x: -4072, y: 229)
                     && desk.reach(of: 11).contains(CGRect(x: -4072, y: 229, width: 1512, height: 982)),
                     "a display can be dragged beyond a monitor on the far side")

        // A display that joins another to the arrangement must not leave it
        // floating, which macOS would rearrange on its own.
        let outer = ArrangedDisplay(id: 12, name: "Outer", frame: CGRect(x: 4072, y: 229, width: 1920, height: 1080), isMain: false)
        var bridge = DisplayArrangement(displays: [center, laptop, outer])
        bridge.move(11, toward: CGPoint(x: 0, y: -982))
        suite.expect(DisplayArrangement.joined(bridge.displays.map(\.frame)),
                     "moving a display that joins another never leaves one floating")
        suite.expect(DisplayArrangement.joined(desk.displays.map(\.frame))
                     && !DisplayArrangement.joined([center.frame, CGRect(x: 5000, y: 0, width: 100, height: 100)]),
                     "displays are joined only through shared edges")

        var nudged = pair
        nudged.move(2, toward: CGPoint(x: 1512, y: 200))
        suite.expect(pair.moves(from: pair).isEmpty
                     && nudged.moves(from: pair) == [DisplayArrangement.Move(id: 2, origin: CGPoint(x: 1512, y: 200))],
                     "only displays that change position are configured")

        let canvasSize = CGSize(width: 300, height: 120)
        let inside = CGRect(x: 40, y: 20, width: 200, height: 80)
        suite.expect(DisplayArrangementZoom.scale(fitting: inside, in: canvasSize, inset: 10) == 1
                     && DisplayArrangementZoom(scale: 1, region: inside, canvas: canvasSize, inset: 10).shift == .zero,
                     "the canvas does not zoom while everything fits")
        let past = CGRect(x: 40, y: 20, width: 200, height: 180)
        let scale = DisplayArrangementZoom.scale(fitting: past, in: canvasSize, inset: 10)
        let zoom = DisplayArrangementZoom(scale: scale, region: past, canvas: canvasSize, inset: 10)
        let shown = CGRect(x: 150 + (past.minX - 150) * scale + zoom.shift.width,
                           y: 60 + (past.minY - 60) * scale + zoom.shift.height,
                           width: past.width * scale, height: past.height * scale)
        suite.expect(scale < 1 && canvasSize.width >= shown.maxX && shown.minY >= 9.99 && shown.maxY <= 110.01,
                     "a display dragged past the edge zooms the canvas out to keep it in view")

        let fit = DisplayArrangementFit(bounds: pair.bounds, in: CGSize(width: 300, height: 120), inset: 10)
        let canvas = CGRect(x: 0, y: 0, width: 300, height: 120)
        let drawn = pair.displays.map { fit.rect($0.frame) }
        suite.expect(drawn.allSatisfy { canvas.insetBy(dx: 9.9, dy: 9.9).contains($0) },
                     "every display fits inside the canvas")
        suite.expect(abs(drawn[0].width / drawn[0].height - main.frame.width / main.frame.height) < 0.001
                     && abs(drawn[1].width / drawn[0].width - external.frame.width / main.frame.width) < 0.001,
                     "the preview keeps each display's shape and their relative sizes")
        let step = fit.distance(CGSize(width: 10, height: 0))
        suite.expect(abs(step.width * fit.scale - 10) < 0.001, "a pointer movement converts back to display points")
    }
}
