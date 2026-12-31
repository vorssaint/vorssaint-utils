// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

/// Scrolling over a pinned capture resizes it around the pointer, inside the
/// visible frame of its screen.
enum ScreenshotPinZoomTests {
    static func run(_ suite: TestSuite) {
        let frame = CGRect(x: 100, y: 100, width: 200, height: 100)
        let anchor = CGPoint(x: 150, y: 150)
        let roomy = CGRect(x: 0, y: 0, width: 2000, height: 2000)
        let small = CGSize(width: 90, height: 60)
        func zoom(_ frame: CGRect, _ delta: CGFloat, at anchor: CGPoint,
                  minimum: CGSize = small, in bounds: CGRect) -> CGRect {
            ScreenshotPinSupport.zoomedFrame(frame, scrollDelta: delta, anchor: anchor,
                                             minimumSize: minimum, bounds: bounds)
        }
        func inside(_ frame: CGRect, _ bounds: CGRect) -> Bool {
            frame.minX >= bounds.minX && frame.maxX <= bounds.maxX
                && frame.minY >= bounds.minY && frame.maxY <= bounds.maxY
        }
        let grown = zoom(frame, 4, at: anchor, in: roomy)
        suite.expect(grown.width > frame.width && abs(grown.width / grown.height - 2) < 0.03,
                     "scrolling up grows a pin in proportion")
        suite.expect(abs((anchor.x - grown.minX) / grown.width - 0.25) < 0.02
                     && abs((anchor.y - grown.minY) / grown.height - 0.5) < 0.02,
                     "the point under the pointer stays under it")
        let shrunk = zoom(frame, -4, at: anchor, in: roomy)
        suite.expect(shrunk.width < frame.width, "scrolling down shrinks a pin")
        let floor = zoom(frame, -12, at: anchor, minimum: CGSize(width: 190, height: 95), in: roomy)
        suite.expect(floor.width >= 190 && floor.height >= 95, "a pin never shrinks below its smallest size")
        let narrow = CGRect(x: 0, y: 0, width: 210, height: 2000)
        let capped = zoom(frame, 12, at: anchor, in: narrow)
        suite.expect(capped.width <= 210 && inside(capped, narrow), "a pin never grows past its screen")
        suite.expect(zoom(frame, 0, at: anchor, minimum: .zero, in: roomy) == frame
                     && zoom(frame, .nan, at: anchor, minimum: .zero, in: roomy) == frame,
                     "no scroll, or an unreadable one, leaves a pin alone")
        let wild = zoom(frame, 500, at: anchor, minimum: .zero, in: roomy)
        suite.expect(wild.width <= frame.width * 1.31, "one huge scroll step is limited")

        // The main display below its menu bar and above a Dock on the bottom.
        let main = CGRect(x: 0, y: 80, width: 1512, height: 870)
        let atLeftEdge = CGRect(x: 0, y: 400, width: 300, height: 200)
        let fromLeft = zoom(atLeftEdge, 8, at: CGPoint(x: 150, y: 500), in: main)
        suite.expect(fromLeft.width > atLeftEdge.width && fromLeft.minX == main.minX && inside(fromLeft, main),
                     "a pin on the left edge grows to the right instead of past the edge")
        let underMenuBar = CGRect(x: 600, y: main.maxY - 200, width: 300, height: 200)
        let fromTop = zoom(underMenuBar, 8, at: CGPoint(x: 750, y: main.maxY - 100), in: main)
        suite.expect(fromTop.height > underMenuBar.height && fromTop.maxY == main.maxY && inside(fromTop, main),
                     "a pin under the menu bar grows downward instead of under it")
        let onDock = CGRect(x: 600, y: main.minY, width: 300, height: 200)
        let fromBottom = zoom(onDock, 8, at: CGPoint(x: 750, y: main.minY + 100), in: main)
        suite.expect(fromBottom.height > onDock.height && fromBottom.minY == main.minY
                     && inside(fromBottom, main),
                     "a pin on the Dock grows upward instead of behind it")
        let centred = CGRect(x: 600, y: 400, width: 300, height: 200)
        let middle = zoom(centred, 8, at: CGPoint(x: 700, y: 450), in: main)
        suite.expect(abs((700 - middle.minX) / middle.width - 1.0 / 3) < 0.01
                     && abs((450 - middle.minY) / middle.height - 0.25) < 0.01 && inside(middle, main),
                     "a pin with room around it keeps the point under the pointer")

        // A second display to the left of and above the main one, so its
        // visible frame starts at negative x and above y zero.
        let secondary = CGRect(x: -1920, y: 950, width: 1920, height: 1055)
        let secondaryPin = CGRect(x: -1920, y: secondary.maxY - 300, width: 400, height: 300)
        let onSecondary = zoom(secondaryPin, 12, at: CGPoint(x: -1900, y: secondary.maxY - 20), in: secondary)
        suite.expect(onSecondary.width > secondaryPin.width && inside(onSecondary, secondary)
                     && onSecondary.minX == secondary.minX && onSecondary.maxY == secondary.maxY,
                     "a pin in the corner of an offset second display stays on that display")
        let secondaryMiddle = CGRect(x: -1200, y: 1300, width: 400, height: 300)
        let keptOnSecondary = zoom(secondaryMiddle, 4, at: CGPoint(x: -1000, y: 1450), in: secondary)
        suite.expect(abs(keptOnSecondary.midX - (-1000)) <= 1 && abs(keptOnSecondary.midY - 1450) <= 1
                     && inside(keptOnSecondary, secondary),
                     "a pin away from the edges of an offset display grows around the pointer")
        let fullHeight = zoom(CGRect(x: -1000, y: 1000, width: 600, height: 900), 12,
                              at: CGPoint(x: -700, y: 1450), in: secondary)
        suite.expect(fullHeight.height <= secondary.height && inside(fullHeight, secondary),
                     "a pin as tall as its display fits within it")

        suite.expect(ScreenshotPinSupport.clamped(CGRect(x: -50, y: 0, width: 3000, height: 3000), to: main)
                     == CGRect(x: main.minX, y: main.maxY - 3000, width: 3000, height: 3000),
                     "a pin larger than its screen keeps its left and top edges on it")
        suite.expect(ScreenshotPinSupport.wheelLines(40, precise: true) == 10
                     && ScreenshotPinSupport.wheelLines(3, precise: false) == 3,
                     "trackpad pixels zoom at the pace of wheel lines")
    }
}
