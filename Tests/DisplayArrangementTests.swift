// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

/// Where a dragged display lands. No display is read or reconfigured.
enum DisplayArrangementTests {
    static func run(_ suite: TestSuite) {
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let monitor = CGSize(width: 2560, height: 1440)
        func drop(_ x: CGFloat, _ y: CGFloat, among others: [CGRect] = [laptop]) -> CGPoint {
            DisplayArrangementSupport.snappedOrigin(
                of: CGRect(origin: CGPoint(x: x, y: y), size: monitor), among: others, alignment: 60)
        }
        suite.expect(drop(-400, -1600) == CGPoint(x: -400, y: -1440),
                     "a display dropped above lands on the top edge where it was let go")
        suite.expect(drop(-500, -1500) == CGPoint(x: -524, y: -1440),
                     "a display dropped nearly centred is centred")
        suite.expect(drop(1700, 30) == CGPoint(x: 1512, y: 0),
                     "a display dropped to the right touches it and lines up with its top")
        suite.expect(drop(6000, 5000) == CGPoint(x: 1512, y: 882),
                     "a display dropped far away is pulled back with part of an edge shared")
        suite.expect(drop(100, 100) != CGPoint(x: 100, y: 100),
                     "a display dropped on another is pushed off it")

        let right = CGRect(x: 1512, y: 0, width: 1512, height: 982)
        let between = CGRect(origin: drop(1400, 0, among: [laptop, right]), size: monitor)
        suite.expect([laptop, right].allSatisfy { between.intersection($0).isEmpty },
                     "with three displays the dropped one overlaps neither of the others")

        let moved = DisplayArrangementSupport.origins(
            [1: laptop, 2: CGRect(x: -524, y: -1440, width: 2560, height: 1440)], main: 2)
        suite.expect(moved == [1: CGPoint(x: 524, y: 1440), 2: .zero],
                     "a new main display moves to the origin and the others keep their places")
    }
}
