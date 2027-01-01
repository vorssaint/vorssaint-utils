// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The production tooltip and tile hover handlers, with windows that only
/// record whether they were ordered in.
enum ShelfTooltipTests {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    class OverlayPanel: NSPanel {
        var shown = false
        override func orderFront(_ sender: Any?) { shown = true }
        override func orderOut(_ sender: Any?) { shown = false }
    }

    final class Window: NSWindow {
        override var isVisible: Bool { true }
    }

    class TileState: NSView {
        let item = "Screenshot.png"
        let closeButton = NSButton()
        var pinBadge: NSImageView?
        static func tooltipText(for item: String) -> String { item }
    }

    static func run(_ suite: TestSuite) {
        _ = NSApplication.shared
        let window = Window(contentRect: CGRect(x: 0, y: 0, width: 276, height: 188),
                            styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 276, height: 188))
        window.contentView = content
        let event = NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!
        func addTile() -> Tile {
            let tile = Tile(frame: CGRect(x: 4, y: 4, width: 78, height: 88))
            content.addSubview(tile)
            return tile
        }
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        var showing: Bool { (ShelfTooltipPopover.shared.panel as? OverlayPanel)?.shown == true }

        let hovered = addTile()
        hovered.mouseEntered(with: event)
        settle()
        suite.expect(showing, "hovering a shelf tile shows its tooltip")
        hovered.mouseExited(with: event)
        suite.expect(!showing, "leaving a shelf tile hides its tooltip")

        hovered.mouseEntered(with: event)
        settle()
        suite.expect(showing, "hovering the tile again shows its tooltip again")
        // The island closing takes the whole page out, not the tile itself.
        content.removeFromSuperview()
        window.contentView = NSView()
        suite.expect(!showing, "a tile that leaves with the island takes its tooltip along")
        window.contentView = content

        hovered.mouseEntered(with: event)
        settle()
        let replacement = Tile(frame: hovered.frame)
        content.replaceSubview(hovered, with: replacement)
        suite.expect(!showing, "a tile replaced under the pointer takes its tooltip along")

        replacement.mouseEntered(with: event)
        replacement.removeFromSuperview()
        settle()
        suite.expect(!showing, "a tile removed before the delay ends never shows a tooltip")

        let leaving = addTile()
        let current = addTile()
        leaving.mouseEntered(with: event)
        current.mouseEntered(with: event)
        settle()
        leaving.removeFromSuperview()
        suite.expect(showing, "removing another tile keeps the hovered tile's tooltip")
        current.removeFromSuperview()
        suite.expect(!showing, "the hovered tile still retires its own tooltip")
    }
}
