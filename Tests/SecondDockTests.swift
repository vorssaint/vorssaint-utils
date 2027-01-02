// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum SecondDockTests {
    static func run(_ suite: TestSuite) {
        typealias App = SecondDockSupport.App
        func tile(_ address: String, type: Int) -> [String: Any] {
            ["tile-data": ["file-data": ["_CFURLString": address, "_CFURLStringType": type]]]
        }

        // MARK: Kept apps
        let pinned = SecondDockSupport.pinnedApps(in: ["persistent-apps": [
            tile("file:///Applications/Two%20Words.app/", type: 15),
            ["tile-data": [String: Any](), "tile-type": "spacer-tile"],
            tile("/Applications/Path 1.app", type: 0),
            tile("https://example.com", type: 15),
        ]])
        suite.expect(pinned.map(\.url.path) == ["/Applications/Two Words.app", "/Applications/Path 1.app"],
                     "kept apps read from both address forms, without spacers or web addresses")
        suite.expect(SecondDockSupport.pinnedApps(in: [:]).isEmpty, "a Dock without kept apps reads as empty")

        // MARK: Merging
        func app(_ path: String) -> App { App(url: URL(fileURLWithPath: path)) }
        let mail = app("/Applications/Mail.app"), notes = app("/Applications/Notes.app")
        let release = app("/Applications/Tool.app"), beta = app("/Applications/Tool Beta.app")
        let items = SecondDockSupport.items(pinned: [mail, release], running: [notes, beta, notes, release])
        suite.expect(items.map(\.app) == [mail, release, notes, beta],
                     "kept apps come first and every copy of an app appears once")
        suite.expect(items.map(\.isRunning) == [false, true, true, true], "only open apps are marked as open")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("second-dock-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let real = folder.appendingPathComponent("System/Safari.app"), link = folder.appendingPathComponent("Safari.app")
        try? FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try? FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let linked = SecondDockSupport.items(pinned: [App(url: link)], running: [App(url: real)])
        suite.expect(linked.count == 1 && linked.first?.isRunning == true,
                     "an app kept through a link is the same app that runs from its target")

        // MARK: Size
        suite.expect(SecondDockSupport.tileSize(preferred: 26, count: 12, screenWidth: 1920) == 26,
                     "icons keep the Dock's size when they fit")
        let crowded = SecondDockSupport.tileSize(preferred: 128, count: 40, screenWidth: 1920)
        suite.expect(crowded < 128 && 40 * (crowded + SecondDockSupport.spacing)
                        + 2 * SecondDockSupport.padding <= 1920,
                     "a crowded row shrinks to fit the display")

        // MARK: Reveal strip, with one display stacked above another
        let upper = CGRect(x: -225, y: 1169, width: 1920, height: 1080)
        let lower = CGRect(x: 0, y: 0, width: 1800, height: 1169)
        suite.expect(SecondDockSupport.isInRevealStrip(CGPoint(x: 700, y: 1172), screen: upper),
                     "the strip works along an edge shared with the display below")
        suite.expect(!SecondDockSupport.isInRevealStrip(CGPoint(x: 700, y: 1169), screen: upper),
                     "the top row of the display below is not the upper display's strip")
        suite.expect(!SecondDockSupport.isInRevealStrip(CGPoint(x: 700, y: 1200), screen: upper)
                        && !SecondDockSupport.isInRevealStrip(CGPoint(x: 700, y: 1172), screen: lower),
                     "a pointer away from the bottom reveals nothing")
        let left = CGRect(x: 0, y: 0, width: 1800, height: 1169), right = CGRect(x: 1800, y: 0, width: 1920, height: 1080)
        suite.expect([1799.0, 1800.0].map { x in
            [left, right].map { SecondDockSupport.isInRevealStrip(CGPoint(x: x, y: 3), screen: $0) }
        } == [[true, false], [false, true]], "side by side displays each own only their part of the bottom edge")

        // MARK: Staying open
        let bar = CGRect(x: 522, y: 1173, width: 426, height: 44)
        func stays(_ x: CGFloat, _ y: CGFloat) -> Bool {
            SecondDockSupport.keepsOpen(CGPoint(x: x, y: y), screen: upper, bar: bar)
        }
        suite.expect(stays(700, 1200) && stays(-200, 1172), "the bar stays over its icons and along the reveal strip")
        suite.expect(!stays(1500, 1200) && !stays(700, 1260) && !stays(700, 1169),
                     "the bar leaves when the pointer works beside it, above it or on the display below")

        // MARK: Which display has the macOS Dock
        func hosts(_ display: CGRect, main: Bool, dock: [CGRect]) -> Bool {
            SecondDockSupport.hostsSystemDock(display: display, isMain: main, displays: [upper, lower], dockFrames: dock)
        }
        suite.expect(hosts(upper, main: false, dock: [upper]) && !hosts(lower, main: true, dock: [upper]),
                     "the display the Dock window covers has the Dock, main or not")
        suite.expect(hosts(lower, main: true, dock: []) && !hosts(upper, main: false, dock: [bar]),
                     "without a matching Dock window the main display is taken to have it")
    }
}
