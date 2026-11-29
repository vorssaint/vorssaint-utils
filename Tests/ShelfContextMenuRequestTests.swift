// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// A right-click that lands while the shelf is still resolving files must not
/// vanish: it shares the running resolution and produces exactly one menu.
enum ShelfContextMenuRequestTests {
    /// An isolated window whose visibility the test controls, like the one the
    /// drag completion tests use: ordering a real panel out needs a running
    /// app, but the rule only reads `isVisible`.
    private final class TestWindow: NSWindow {
        var shown = true
        override var isVisible: Bool { shown }
    }

    static func run(_ suite: TestSuite) {
        var requests = ShelfContextMenuRequests<String>()
        suite.expect(requests.begin("first"), "the first click starts the resolution")
        suite.expect(requests.finish(windowIsOpen: true) == "first",
               "a click with no rival shows its own menu once")
        suite.expect(requests.finish(windowIsOpen: true) == nil,
               "a finished resolution cannot show a second menu")

        requests = ShelfContextMenuRequests<String>()
        suite.expect(requests.begin("first"), "the first click starts the resolution")
        suite.expect(!requests.begin("second"),
               "a click during the resolution waits instead of being swallowed")
        suite.expect(!requests.begin("third"), "later clicks wait on the same resolution")
        suite.expect(requests.finish(windowIsOpen: true) == "third",
               "the waiters produce exactly one menu, for the latest click")
        suite.expect(requests.finish(windowIsOpen: true) == nil,
               "the remembered clicks never produce a second menu")

        requests = ShelfContextMenuRequests<String>()
        _ = requests.begin("first")
        _ = requests.begin("second")
        suite.expect(requests.finish(windowIsOpen: false) == nil,
               "a window closed while resolving shows no menu")
        suite.expect(requests.begin("after"), "the queue is clean for the next click")
        suite.expect(requests.finish(windowIsOpen: true) == "after",
               "a later click still gets its menu after a closed window")

        // MARK: Pending actions are bound to their own request

        let fileA = UUID()
        let fileB = UUID()
        let leafA = ShelfActionLeaf(id: fileA, path: "/tmp/a.txt")
        let leafB = ShelfActionLeaf(id: fileB, path: "/tmp/b.txt")
        let menuA = ShelfActionRequest(presentation: .contextMenu, leaves: [leafA])
        let menuB = ShelfActionRequest(presentation: .contextMenu, leaves: [leafB])
        let shareA = ShelfActionRequest(presentation: .shareSheet, leaves: [leafA])

        var flights = ShelfActionFlights<ShelfActionRequest>()
        suite.expect(flights.begin(menuA), "the first right-click starts its own walk")
        suite.expect(flights.begin(menuB),
               "a right-click on another file starts its own walk instead of sharing the first selection")
        suite.expect(!flights.begin(menuA),
               "a repeated request for the same files is absorbed, so its menu presents once")
        suite.expect(flights.begin(shareA),
               "the share sheet for the same files is a separate action and still presents")
        suite.expect(!flights.begin(shareA),
               "a repeated share request produces one presentation")
        flights.finish(menuA)
        flights.finish(menuB)
        flights.finish(shareA)
        suite.expect(flights.count == 0 && flights.begin(menuA),
               "a request can start again once its walk lands")

        flights.finish(menuA)
        let selectionKey = ShelfActionRequest(presentation: .contextMenu,
                                              leaves: [leafA, leafB])
        suite.expect(flights.begin(menuA) && flights.begin(selectionKey),
               "a selection that grew during the walk is another request, not the old one")
        flights.finish(menuA)
        flights.finish(selectionKey)
        let healedA = ShelfActionRequest(
            presentation: .contextMenu,
            leaves: [ShelfActionLeaf(id: fileA, path: "/tmp/renamed.txt")])
        suite.expect(flights.begin(menuA) && flights.begin(healedA),
               "a file healed to a new path during a walk is a new request")

        // MARK: A delayed menu needs its tile and window

        let window = TestWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100),
                                styleMask: .borderless, backing: .buffered, defer: true)
        let otherWindow = TestWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 100),
                                     styleMask: .borderless, backing: .buffered, defer: true)
        let tile = NSView(frame: CGRect(x: 0, y: 0, width: 78, height: 88))
        window.contentView = tile
        suite.expect(ShelfTilePresentation.isStillOnScreen(view: tile, in: window),
               "a tile in the visible window it was clicked in may present its menu")
        suite.expect(!ShelfTilePresentation.isStillOnScreen(view: tile, in: otherWindow),
               "a tile clicked in another window cannot present there")

        // Closing the shelf orders its panel out but keeps the tiles attached.
        window.shown = false
        suite.expect(!ShelfTilePresentation.isStillOnScreen(view: tile, in: window),
               "hiding the shelf while files resolve drops the delayed menu")
        window.shown = true

        let container = NSView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        container.addSubview(tile)
        window.contentView = container
        suite.expect(ShelfTilePresentation.isStillOnScreen(view: tile, in: window),
               "a tile in an ordinary visible window may present")
        container.isHidden = true
        suite.expect(!ShelfTilePresentation.isStillOnScreen(view: tile, in: window),
               "a tile under a hidden ancestor cannot present")
        container.isHidden = false

        window.contentView = nil
        suite.expect(!ShelfTilePresentation.isStillOnScreen(view: tile, in: window),
               "a tile detached from its window cannot present")
    }
}
