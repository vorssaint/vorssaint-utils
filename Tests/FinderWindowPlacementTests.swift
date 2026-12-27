// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum FinderWindowPlacementTests {
    static func run(_ suite: TestSuite) {
        let display = CGRect(x: 0, y: 33, width: 1512, height: 852)
        let left = CGRect(x: -1513, y: -100, width: 1513, height: 920)
        func window(_ x: Int, width: Int) -> CGRect {
            CGRect(x: x, y: 130, width: width, height: 480)
        }
        for (x, width, target) in [(40, 650, window(690, width: 650)),
                                   (820, 650, window(170, width: 650)),
                                   (60, 920, window(980, width: 532)),
                                   (512, 500, window(1012, width: 500))] {
            let source = window(x, width: width)
            let pair = FinderWindowPlacement.layout(source: source, work: display, split: false)
            suite.expect(pair?.original == source && pair?.new == target, "preserve original at x=\(x) and align adjacent edges")
        }
        let pair = FinderWindowPlacement.layout(source: window(-1350, width: 920), work: left, split: true)
        suite.expect(pair?.original.maxX == pair?.new.minX && pair?.original.minX == left.minX
                     && pair?.new.maxX == left.maxX && pair?.new.height == pair?.original.height,
                     "split an odd-width secondary display without gaps")
        let crossing = window(-600, width: 800)
        suite.expect(FinderWindowPlacement.workArea(for: crossing, screens: [display, left]) == nil,
                     "leave spanning windows alone")
        for screen in [window(0, width: 999), window(3000, width: 1200)] {
            suite.expect(FinderWindowPlacement.workArea(for: window(0, width: 600), screens: [screen]) == nil,
                         "skip narrow or disconnected displays")
        }
        let wide = window(10, width: 1400)
        suite.expect(FinderWindowPlacement.layout(source: wide, work: display, split: false) == nil,
                     "no space leaves placement to Finder unless splitting is enabled")
        let folder = URL(fileURLWithPath: "/Studio/Assets")
        for path in ["/Studio", "/Studio/Assets", "/Studio/Assets/Photos"] {
            suite.expect(FinderWindowPlacement.matchesSource(URL(fileURLWithPath: path), destination: folder),
                         "recognize the parent, same folder and path bar ancestors")
        }
        suite.expect(!FinderWindowPlacement.matchesSource(URL(fileURLWithPath: "/Studio/Assets2"), destination: folder),
                     "do not move unrelated windows with a shared path prefix")
    }
}
