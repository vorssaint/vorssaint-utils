// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

enum WindowReservedEdgesTests {
    static func run(_ suite: TestSuite) {
        typealias Support = WindowReservedEdgesSupport
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)

        suite.expect(Support.adjustedFrame(visible, insets: .init()) == visible,
                     "no reserved edges preserve the visible frame")
        suite.expect(Support.adjustedFrame(visible, insets: .init(right: 115))
            == CGRect(x: 0, y: 0, width: 1397, height: 944),
                     "a right reservation trims only the right side")
        suite.expect(Support.adjustedFrame(visible, insets: .init(top: 20, left: 10, bottom: 30, right: 40))
            == CGRect(x: 10, y: 30, width: 1462, height: 894),
                     "each edge trims its own side, with top taken from maxY")

        let offset = CGRect(x: 1512, y: 100, width: 1920, height: 1055)
        suite.expect(Support.adjustedFrame(offset, insets: .init(left: 50))
            == CGRect(x: 1562, y: 100, width: 1870, height: 1055),
                     "reservations follow a display's origin")

        let small = CGRect(x: 0, y: 0, width: 400, height: 300)
        let squeezed = Support.adjustedFrame(small, insets: .init(left: 300, right: 300))
        suite.expect(squeezed.width == 80 && squeezed.minX == 160,
                     "oversized reservations keep 80pt and shrink both sides in proportion")

        let placed = WindowLayoutGeometry.rect(for: .rightHalf, current: visible,
                                               visibleFrame: Support.adjustedFrame(visible, insets: .init(right: 115)))
        suite.expect(placed.maxX == 1397 && placed.minX == 698,
                     "a right half ends at the reservation instead of the screen edge")

        suite.expect(Support.sanitized(-5) == 0 && Support.sanitized(5000) == Support.pointsRange.upperBound,
                     "stored reservations are clamped to the settings range")
    }
}
