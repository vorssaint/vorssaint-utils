// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

enum NotchVolumeBannerTests {
    static func run(_ suite: TestSuite) {
        typealias Banner = NotchVolumeBannerSupport
        suite.expect(Banner.identifier == "volume-system-banner", "the volume banner is recognized")

        let builtIn = CGRect(x: 0, y: 0, width: 1710, height: 1107)
        let banner = CGRect(x: 1355, y: 34, width: 352, height: 153)
        let arrangements: [[CGRect]] = [
            [builtIn],
            [builtIn, CGRect(x: -2560, y: -1440, width: 2560, height: 1440)],
            [CGRect(x: 1710, y: 0, width: 1920, height: 1080), builtIn],
            [builtIn, CGRect(x: 0, y: -1080, width: 1920, height: 1080)],
            [builtIn, CGRect(x: -1920, y: 0, width: 1920, height: 1080), CGRect(x: 1710, y: -400, width: 1080, height: 1920)],
            [builtIn, CGRect(x: 200, y: 1107, width: 2560, height: 1440)]
        ]
        for screens in arrangements {
            // The banner shows under the menu bar of whichever display is active.
            let shown = screens.map { CGRect(x: $0.maxX - 355, y: $0.minY + 34, width: 352, height: 153) }
            for banner in [banner] + shown {
                guard let origin = Banner.hiddenOrigin(for: banner, screens: screens) else {
                    suite.expect(false, "a banner on a display has somewhere to go: \(screens)")
                    continue
                }
                let moved = CGRect(origin: origin, size: banner.size)
                suite.expect(screens.allSatisfy { !moved.intersects($0) }, "the moved banner is on no display: \(screens)")
                suite.expect(Banner.isOffScreen(moved, screens: screens), "the moved banner reads as hidden: \(screens)")
                suite.expect(Banner.hiddenOrigin(for: moved, screens: screens) == nil,
                             "a hidden banner is not moved again: \(screens)")
            }
        }
        suite.expect(!Banner.isOffScreen(banner, screens: [builtIn]), "a banner in place reads as shown")
        restoring(suite, builtIn: builtIn, banner: banner)
        suite.expect(Banner.hiddenOrigin(for: banner, screens: []) == nil && !Banner.isOffScreen(banner, screens: []),
                     "without a readable display the banner is left alone")
    }

    /// A banner comes back to its own place while a display still shows that
    /// place, and to the same spot on the main display once it does not.
    private static func restoring(_ suite: TestSuite, builtIn: CGRect, banner: CGRect) {
        typealias Banner = NotchVolumeBannerSupport
        let external = CGRect(x: 1710, y: 0, width: 2560, height: 1440)
        let onExternal = CGRect(x: external.maxX - 355, y: 34, width: 352, height: 153)
        suite.expect(Banner.display(for: onExternal, screens: [builtIn, external]) == external
                        && Banner.display(for: banner, screens: [builtIn, external]) == builtIn,
                     "a banner belongs to the display that shows it")
        suite.expect(Banner.display(for: banner, screens: []) == nil, "without a readable display a banner has none")

        suite.expect(Banner.restoredOrigin(size: onExternal.size, origin: onExternal.origin, display: external,
                                           screens: [builtIn, external]) == onExternal.origin,
                     "a banner whose display is still connected goes back to its own place")
        suite.expect(Banner.restoredOrigin(size: banner.size, origin: banner.origin, display: builtIn,
                                           screens: [external, builtIn]) == banner.origin,
                     "a banner on a display that is no longer the main one still goes back to its own place")

        // The external display narrowed while the banner was away: only part
        // of its old place is still on a display.
        let narrowed = CGRect(x: 1710, y: 0, width: 2400, height: 1350)
        let pulled = Banner.restoredOrigin(size: onExternal.size, origin: onExternal.origin, display: external,
                                           screens: [builtIn, narrowed])
        suite.expect(pulled.map { narrowed.contains(CGRect(origin: $0, size: onExternal.size)) && $0.y == onExternal.minY } == true,
                     "a banner whose place is only partly on a display comes back fully inside it")

        let arrangements: [[CGRect]] = [
            [builtIn],
            [CGRect(x: 0, y: 0, width: 1920, height: 1080)],
            [CGRect(x: -1440, y: -900, width: 1440, height: 900), builtIn],
            [CGRect(x: 0, y: 0, width: 300, height: 120)]
        ]
        for screens in arrangements {
            guard let origin = Banner.restoredOrigin(size: onExternal.size, origin: onExternal.origin, display: external,
                                                     screens: screens) else {
                suite.expect(false, "a banner whose display was unplugged has somewhere to go: \(screens)")
                continue
            }
            let main = screens[0]
            let restored = CGRect(origin: origin, size: onExternal.size)
            suite.expect(!Banner.isOffScreen(restored, screens: screens) && main.intersects(restored),
                         "a banner whose display was unplugged comes back on the main display: \(screens)")
            suite.expect(restored.minX >= main.minX && restored.minY >= main.minY
                            && (restored.maxX <= main.maxX || main.width < restored.width)
                            && (restored.maxY <= main.maxY || main.height < restored.height),
                         "a banner brought to another display stays inside it where it fits: \(screens)")
        }
        let moved = Banner.restoredOrigin(size: onExternal.size, origin: onExternal.origin, display: external,
                                          screens: [builtIn])
        suite.expect(moved.map { abs($0.x - banner.minX) <= 2 && $0.y == banner.minY } == true,
                     "a banner keeps its spot under the menu bar when it moves to the main display")
        suite.expect(Banner.restoredOrigin(size: banner.size, origin: banner.origin, display: builtIn, screens: []) == nil,
                     "without a readable display the banner is left where it is")
    }
}
