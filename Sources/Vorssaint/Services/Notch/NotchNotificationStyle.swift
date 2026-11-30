// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Where a mirrored notification appears. The island keeps its banner beside
/// the camera; the other two show a card of their own, either hanging below
/// the island or in the screen's top corner, drawn unlike the system banner.
enum NotchNotificationStyle: String, CaseIterable, Identifiable {
    case island, card, corner

    var id: String { rawValue }

    static func current(in defaults: UserDefaults = .standard) -> NotchNotificationStyle {
        NotchNotificationStyle(rawValue: defaults.string(forKey: DefaultsKey.notchNotificationStyle) ?? "") ?? .island
    }

    var showsCard: Bool { self != .island }
}

enum NotchNotificationCardLayout {
    static let cardWidth: CGFloat = 360
    static let cornerWidth: CGFloat = 340
    /// Air between the menu bar and a card hanging below the island.
    static let islandGap: CGFloat = 6
    /// The corner card keeps the same margins as the menu bar's own edge.
    static let cornerInset: CGFloat = 12
    /// Long enough to read a two-line message; hovering holds the card.
    static let duration: TimeInterval = 5
    /// After the pointer leaves, a card read already goes sooner.
    static let durationAfterHover: TimeInterval = 2

    static func width(for style: NotchNotificationStyle) -> CGFloat {
        style == .corner ? cornerWidth : cardWidth
    }

    /// The card's frame in screen coordinates (origin at the bottom left).
    /// Below the island it is centred under the camera; in the corner it
    /// sits under the menu bar at the trailing edge of the visible area.
    /// An open island in the card's way pushes it down below the island.
    static func frame(for style: NotchNotificationStyle, size: CGSize, screen: CGRect,
                      visible: CGRect, menuBarHeight: CGFloat, openIsland: CGRect? = nil) -> CGRect {
        var top = visible.maxY > screen.minY && visible.maxY <= screen.maxY ? visible.maxY : screen.maxY - menuBarHeight
        if style != .corner, let island = openIsland, screen.intersects(island),
           island.minX < screen.midX + size.width / 2, island.maxX > screen.midX - size.width / 2 {
            top = min(top, island.minY)
        }
        switch style {
        case .corner:
            return CGRect(x: max(visible.minX, visible.maxX - size.width - cornerInset),
                          y: top - size.height - cornerInset, width: size.width, height: size.height)
        case .card, .island:
            return CGRect(x: screen.midX - size.width / 2, y: top - size.height - islandGap,
                          width: size.width, height: size.height)
        }
    }
}
