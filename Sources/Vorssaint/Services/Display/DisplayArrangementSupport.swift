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

    static func decodeNicknames(_ raw: String?) -> [String: String] {
        guard let raw, let data = raw.data(using: .utf8),
              let stored = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return stored
    }

    static func encodeNicknames(_ nicknames: [String: String]) -> String {
        guard let data = try? JSONEncoder().encode(nicknames), let string = String(data: data, encoding: .utf8)
        else { return "" }
        return string
    }

    /// A saved arrangement: every display's own CoreGraphics origin at the
    /// time it was saved, keyed by `DisplayIdentity.key`. Reapplying these
    /// origins reproduces the whole layout, main screen included — whichever
    /// display's saved origin was (0, 0) lands back at (0, 0).
    struct DisplayProfile: Codable, Equatable {
        let name: String
        let origins: [String: CGPoint]
    }

    static func decodeProfiles(_ raw: String?) -> [DisplayProfile] {
        guard let raw, let data = raw.data(using: .utf8),
              let stored = try? JSONDecoder().decode([DisplayProfile].self, from: data)
        else { return [] }
        return stored
    }

    static func encodeProfiles(_ profiles: [DisplayProfile]) -> String {
        guard let data = try? JSONEncoder().encode(profiles), let string = String(data: data, encoding: .utf8)
        else { return "" }
        return string
    }

    /// The saved profile whose displays are exactly the ones connected now —
    /// not a subset or superset, so a profile for a two-display desk never
    /// fires with only one of them plugged in.
    static func matchingProfile(_ profiles: [DisplayProfile], connected: Set<String>) -> DisplayProfile? {
        profiles.first { Set($0.origins.keys) == connected }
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
        /// Whichever display currently sits at CoreGraphics origin (0, 0) —
        /// the one with the menu bar. Not separate state to track: it falls
        /// straight out of the live bounds `layout` already has.
        let isMain: Bool
    }

    /// The scale and the extra centering offset `layout`/`unlayout` share,
    /// computed once so the two stay exact inverses of each other.
    private static func placement(for screens: [ScreenInfo], fitting box: CGSize, padding: CGFloat) -> (unionFrame: CGRect, scale: CGFloat, offset: CGPoint)? {
        guard let first = screens.first else { return nil }
        let unionFrame = screens.reduce(first.bounds) { union, screen in union.union(screen.bounds) }
        let availableWidth = box.width - 2 * padding
        let availableHeight = box.height - 2 * padding
        let scaleX = availableWidth / unionFrame.width
        let scaleY = availableHeight / unionFrame.height
        let scale = min(scaleX, scaleY)
        guard scale.isFinite, scale > 0 else { return nil }
        // Centers the scaled union inside the box: padding plus half of
        // whatever room is left over once the union's own size is removed,
        // so the arrangement sits in the middle rather than hugging the
        // top-left corner when the union's aspect ratio doesn't match the
        // box's.
        let extraX = (availableWidth - unionFrame.width * scale) / 2
        let extraY = (availableHeight - unionFrame.height * scale) / 2
        return (unionFrame, scale, CGPoint(x: padding + extraX, y: padding + extraY))
    }

    static func layout(_ screens: [ScreenInfo], fitting box: CGSize, padding: CGFloat) -> [ArrangementTile] {
        let visible = visibleTiles(screens)
        guard let placement = placement(for: visible, fitting: box, padding: padding) else { return [] }
        return visible.map { screen in
            let translatedX = screen.bounds.origin.x - placement.unionFrame.origin.x
            let translatedY = screen.bounds.origin.y - placement.unionFrame.origin.y
            let scaledFrame = CGRect(
                x: translatedX * placement.scale + placement.offset.x,
                y: translatedY * placement.scale + placement.offset.y,
                width: screen.bounds.width * placement.scale,
                height: screen.bounds.height * placement.scale
            )
            return ArrangementTile(id: screen.id, frame: scaledFrame, isMain: screen.bounds.origin == .zero)
        }
    }

    /// Inverts `layout`'s scale/translate/center: maps a map-space point
    /// (e.g. a dragged tile's frame origin) back to the matching
    /// screen-space point.
    static func unlayout(_ point: CGPoint, screens: [ScreenInfo], fitting box: CGSize, padding: CGFloat) -> CGPoint {
        let visible = visibleTiles(screens)
        guard let placement = placement(for: visible, fitting: box, padding: padding) else { return point }
        let screenX = (point.x - placement.offset.x) / placement.scale + placement.unionFrame.origin.x
        let screenY = (point.y - placement.offset.y) / placement.scale + placement.unionFrame.origin.y
        return CGPoint(x: screenX, y: screenY)
    }

    /// The new CoreGraphics origin every screen needs so `mainID` ends up at
    /// (0, 0) — the menu bar moves to that display — while every other
    /// display keeps its position relative to it. `nil` when `mainID` isn't
    /// one of the given screens.
    static func originsSettingMain(_ screens: [ScreenInfo], mainID: DisplayIdentity) -> [DisplayIdentity: CGPoint]? {
        guard let chosen = screens.first(where: { $0.id == mainID }) else { return nil }
        let shift = chosen.bounds.origin
        return Dictionary(uniqueKeysWithValues: screens.map {
            ($0.id, CGPoint(x: $0.bounds.origin.x - shift.x, y: $0.bounds.origin.y - shift.y))
        })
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
