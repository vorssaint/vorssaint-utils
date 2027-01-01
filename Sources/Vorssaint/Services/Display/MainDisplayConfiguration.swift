// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ColorSync
import CoreGraphics
import Foundation

struct MainDisplayChoice: Equatable {
    let id: String
    let displayID: CGDirectDisplayID
    let name: String
    let isMain: Bool
}

enum MainDisplayConfiguration {
    static func choices(screenNames: [CGDirectDisplayID: String],
                        excluding disabled: Set<CGDirectDisplayID>) -> [MainDisplayChoice] {
        let main = CGMainDisplayID()
        typealias Screen = (displayID: CGDirectDisplayID, uuid: String, name: String)
        let screens = screenNames.sorted { $0.key < $1.key }.compactMap { id, name -> Screen? in
            guard !disabled.contains(id), CGDisplayIsActive(id) != 0,
                  CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
            return (id, CFUUIDCreateString(nil, uuid) as String, name)
        }
        return screens.map { id, uuid, name in
            // Identical monitors can report the same name and hardware UUID.
            // Bind actions to this connection so a stale result cannot select its twin.
            let sameName = screens.filter { $0.name == name }
            let label = sameName.count > 1
                ? "\(name) (\(sameName.prefix { $0.displayID != id }.count + 1))" : name
            let key = "\(uuid)-\(id)"
            return MainDisplayChoice(id: key, displayID: id, name: label, isMain: id == main)
        }
    }

    /// Quartz designates the display at (0, 0) as main. Translate every independent
    /// desktop by the same offset so the user's arrangement stays intact.
    static func apply(_ target: CGDirectDisplayID, desktopIDs: [CGDirectDisplayID]) -> Bool {
        guard Thread.isMainThread, desktopIDs.contains(target),
              desktopIDs.contains(CGMainDisplayID()),
              desktopIDs.allSatisfy({ CGDisplayIsActive($0) != 0
                  && CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }) else { return false }
        if CGMainDisplayID() == target { return true }

        let origin = CGDisplayBounds(target).origin
        var positions: [(id: CGDirectDisplayID, x: Int32, y: Int32)] = []
        for id in desktopIDs {
            let bounds = CGDisplayBounds(id)
            guard !bounds.isEmpty,
                  let x = Int32(exactly: bounds.origin.x - origin.x),
                  let y = Int32(exactly: bounds.origin.y - origin.y) else { return false }
            positions.append((id, x, y))
        }

        var reference: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&reference) == .success, let configuration = reference
        else { return false }
        for position in positions {
            guard CGConfigureDisplayOrigin(configuration, position.id, position.x, position.y) == .success else {
                CGCancelDisplayConfiguration(configuration)
                return false
            }
        }
        return CGCompleteDisplayConfiguration(configuration, .permanently) == .success
            && CGMainDisplayID() == target
    }
}
