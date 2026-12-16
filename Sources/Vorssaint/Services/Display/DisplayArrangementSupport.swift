// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum DisplayArrangementSupport {
    struct DisplayIdentity: Hashable {
        let key: String
    }

    static func identity(vendor: UInt32, model: UInt32, serial: UInt32, name: String) -> DisplayIdentity {
        let key = if serial != 0 {
            "\(vendor):\(model):\(serial)"
        } else {
            "name:\(name)"
        }
        return DisplayIdentity(key: key)
    }

    static func newlyConnected(previous: Set<DisplayIdentity>, current: Set<DisplayIdentity>) -> Set<DisplayIdentity> {
        current.subtracting(previous)
    }

    static func parseQuietList(_ stored: String) -> Set<String> {
        guard !stored.isEmpty else { return [] }
        return Set(stored.split(separator: ",").map { String($0) })
    }

    static func encodeQuietList(_ keys: Set<String>) -> String {
        keys.sorted().joined(separator: ",")
    }

    static func isQuiet(_ identity: DisplayIdentity, quietList: Set<String>) -> Bool {
        quietList.contains(identity.key)
    }

    struct ScreenInfo: Equatable {
        let id: DisplayIdentity
        let bounds: CGRect
        let isMirrored: Bool
    }

    static func visibleTiles(_ screens: [ScreenInfo]) -> [ScreenInfo] {
        screens.filter { !$0.isMirrored }
    }

    struct ArrangementTile: Equatable {
        let id: DisplayIdentity
        let frame: CGRect
    }

    static func layout(_ screens: [ScreenInfo], fitting box: CGSize, padding: CGFloat) -> [ArrangementTile] {
        let visible = visibleTiles(screens)
        guard !visible.isEmpty else { return [] }

        // Calculate the union of all screen bounds
        let unionFrame = visible.reduce(visible[0].bounds) { union, screen in
            union.union(screen.bounds)
        }

        // Translate so the union origin is at (0, 0)
        let unionWidth = unionFrame.width
        let unionHeight = unionFrame.height

        // Calculate scale to fit within the box with padding
        let availableWidth = box.width - 2 * padding
        let availableHeight = box.height - 2 * padding
        let scaleX = availableWidth / unionWidth
        let scaleY = availableHeight / unionHeight
        let scale = min(scaleX, scaleY, 1.0)  // Don't scale up

        // Create tiles with translated and scaled frames
        return visible.map { screen in
            let translatedX = screen.bounds.origin.x - unionFrame.origin.x
            let translatedY = screen.bounds.origin.y - unionFrame.origin.y
            let scaledFrame = CGRect(
                x: translatedX * scale + padding,
                y: translatedY * scale + padding,
                width: screen.bounds.width * scale,
                height: screen.bounds.height * scale
            )
            return ArrangementTile(id: screen.id, frame: scaledFrame)
        }
    }

    static func shouldAutoOpen(acceptsUserInteraction: Bool, expanded: Bool, currentModule: NotchModule?) -> Bool {
        guard acceptsUserInteraction else { return false }
        if !expanded { return true }
        return currentModule == .displays
    }

    enum CountdownAction: Equatable {
        case cancel
        case schedule(TimeInterval)
    }

    static func countdownAction(duration: TimeInterval, hovering: Bool, dragging: Bool) -> CountdownAction? {
        guard duration > 0 else { return nil }
        if hovering || dragging { return .cancel }
        return .schedule(duration)
    }
}
