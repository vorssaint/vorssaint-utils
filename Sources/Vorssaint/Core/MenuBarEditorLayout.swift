// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Anything the menu bar editor can show, hide or drag.
enum MenuBarEditorItem: Hashable {
    /// The app's own icon.
    case appIcon
    /// A pinned control, by its catalog id.
    case control(String)
    /// A live reading, by the raw value of its metric.
    case metric(String)

    private static let scheme = "vorssaint-menu-bar:"

    /// What a drag carries. The prefix tells the app's own items from any
    /// other text dropped on the editor.
    var payload: String {
        switch self {
        case .appIcon: return Self.scheme + "icon"
        case .control(let id): return Self.scheme + "control:" + id
        case .metric(let id): return Self.scheme + "metric:" + id
        }
    }

    init?(payload: String) {
        guard payload.hasPrefix(Self.scheme) else { return nil }
        let parts = payload.dropFirst(Self.scheme.count).split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count) {
        case ("icon", 1): self = .appIcon
        case ("control", 2): self = .control(parts[1])
        case ("metric", 2): self = .metric(parts[1])
        default: return nil
        }
    }
}

/// What the app puts in the menu bar, in the order the editor draws it.
struct MenuBarEditorLayout: Equatable {
    /// Pinned and available right now, in the order they were pinned.
    var controls: [String] = []
    /// Switched on and available right now, in their saved order.
    var metrics: [String] = []
    var separateMetrics = false
    /// The person chose to do without the app icon.
    var hidesIcon = false
    /// Dynamic Island stands in for the icon, whatever else is in the bar.
    var islandHidesIcon = false

    /// The icon was switched off but stays, because without it nothing in the
    /// menu bar would lead back to the app.
    var iconIsNeeded: Bool {
        hidesIcon && !islandHidesIcon && controls.isEmpty && metrics.isEmpty
    }

    var showsIcon: Bool { !islandHidesIcon && (!hidesIcon || iconIsNeeded) }

    /// macOS seats a new item to the left of the ones already there, and
    /// combined readings share the icon's own item.
    var items: [MenuBarEditorItem] {
        let buttons = controls.reversed().map(MenuBarEditorItem.control)
        let readings = metrics.map(MenuBarEditorItem.metric)
        let icon = showsIcon ? [MenuBarEditorItem.appIcon] : []
        return buttons + (separateMetrics ? readings + icon : icon + readings)
    }

    /// The menu bar's part of a screen. A bar that hides itself leaves the
    /// whole screen visible, so its usual thickness is the least it can be.
    static func menuBarFrame(screen: CGRect, visible: CGRect, thickness: CGFloat) -> CGRect {
        let height = max(thickness, screen.maxY - visible.maxY)
        return CGRect(x: screen.minX, y: screen.maxY - height, width: screen.width, height: height)
    }

    /// The saved order with one reading moved in front of another.
    static func moving(_ metric: String, before target: String, in order: [String]) -> [String] {
        guard metric != target, order.contains(metric), order.contains(target) else { return order }
        var result = order.filter { $0 != metric }
        result.insert(metric, at: result.firstIndex(of: target) ?? result.endIndex)
        return result
    }
}
