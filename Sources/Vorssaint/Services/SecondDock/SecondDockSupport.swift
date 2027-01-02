// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// The second Dock's decisions, kept apart from windows and live apps.
enum SecondDockSupport {
    struct App: Equatable {
        let url: URL

        /// Links are followed because Safari in /Applications is one, to the
        /// copy that runs. A bundle id would merge a beta with its release.
        var key: String { url.resolvingSymlinksInPath().standardizedFileURL.path }
    }

    struct Item: Equatable, Identifiable {
        let app: App
        let isRunning: Bool
        var id: String { app.key }
    }

    static let revealStripHeight: CGFloat = 8
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 8

    /// The apps kept in the Dock, in order. Spacers and damaged tiles have no
    /// file address and are left out.
    static func pinnedApps(in dock: [String: Any]) -> [App] {
        (dock["persistent-apps"] as? [[String: Any]] ?? []).compactMap { entry in
            guard let tile = entry["tile-data"] as? [String: Any],
                  let file = tile["file-data"] as? [String: Any],
                  let address = file["_CFURLString"] as? String,
                  !address.isEmpty
            else { return nil }
            // Type 0 is a plain path; the Dock itself writes 15, a file URL.
            let isPath = (file["_CFURLStringType"] as? Int) == 0
            guard let url = isPath ? URL(fileURLWithPath: address) : URL(string: address),
                  url.isFileURL
            else { return nil }
            return App(url: url)
        }
    }

    /// Kept apps first, then the other open ones, each app once.
    static func items(pinned: [App], running: [App]) -> [Item] {
        let runningKeys = Set(running.map(\.key))
        var seen = Set<String>()
        return (pinned + running).compactMap { app in
            seen.insert(app.key).inserted
                ? Item(app: app, isRunning: runningKeys.contains(app.key)) : nil
        }
    }

    /// The Dock's own icon size, made smaller when the row would not fit.
    static func tileSize(preferred: Double?, count: Int, screenWidth: CGFloat) -> CGFloat {
        let wanted = min(max(CGFloat(preferred ?? 48), 16), 128)
        let fitting = (screenWidth - 2 * padding) / CGFloat(max(count, 1)) - spacing
        return max(min(wanted, fitting.rounded(.down)), 8)
    }

    /// Whether the pointer is on the bottom strip of a display. A display
    /// below shares this edge, and its top row reports y == minY, so that
    /// value belongs to the other display.
    static func isInRevealStrip(_ point: CGPoint, screen: CGRect) -> Bool {
        isInBand(point, screen: screen, top: screen.minY + revealStripHeight)
    }

    /// Whether the pointer still keeps the open bar up: over it, with a small
    /// margin, or on the strip that reveals it.
    static func keepsOpen(_ point: CGPoint, screen: CGRect, bar: CGRect) -> Bool {
        isInRevealStrip(point, screen: screen)
            || (isInBand(point, screen: screen, top: bar.maxY + 12)
                && point.x >= bar.minX - 12 && point.x <= bar.maxX + 12)
    }

    /// The macOS Dock's window covers exactly the display it lives on.
    /// shortcut: with no such window the main display is assumed, revisit if macOS drops that window.
    static func hostsSystemDock(display: CGRect, isMain: Bool, displays: [CGRect], dockFrames: [CGRect]) -> Bool {
        dockFrames.contains(where: displays.contains) ? dockFrames.contains(display) : isMain
    }

    static func isInBand(_ point: CGPoint, screen: CGRect, top: CGFloat) -> Bool {
        point.x >= screen.minX && point.x < screen.maxX && point.y > screen.minY && point.y <= top
    }
}
