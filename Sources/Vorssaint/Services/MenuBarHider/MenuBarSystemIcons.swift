// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The system's own icons that System Settings > Menu Bar can remove, by the
/// key Control Center keeps each one under. The clock, Control Center and the
/// privacy indicators are left out on purpose.
enum MenuBarSystemIcon: String, CaseIterable {
    case wifi = "WiFi"
    case bluetooth = "Bluetooth"
    case sound = "Sound"
    case airDrop = "AirDrop"
    case focus = "FocusModes"
    case nowPlaying = "NowPlaying"
    case userSwitcher = "UserSwitcher"

    /// Shares the list of choices with the apps, whose ids never hold a colon
    /// first unless they are a group.
    var id: String { ":system:" + rawValue }

    static let off = 8
    /// Set for an icon that is always shown and for one shown while active.
    static let shownBit = 2
}

/// Same contract as `MenuBarAppTransaction`: journal first, and never undo a
/// choice the user made. The journal keeps each original value, because "shown
/// while active" and "never changed" are not the same as "shown".
struct MenuBarSystemTransaction {
    /// Nil when Control Center holds no value and applies its default.
    let read: (MenuBarSystemIcon) -> Int?
    let write: (MenuBarSystemIcon, Int?) throws -> Void
    let journal: ([String: Int]) throws -> Void

    /// Stands for a missing value in the journal.
    static let absent = -1

    struct Outcome {
        let values: [MenuBarSystemIcon: Int]
        let owned: [String: Int]
        let changed: Bool
    }

    func apply(hidden: Set<String>, owned: [String: Int]) throws -> Outcome {
        var values: [MenuBarSystemIcon: Int] = [:]
        var next: [String: Int] = [:]
        var changes: [(MenuBarSystemIcon, Int?)] = []
        for icon in MenuBarSystemIcon.allCases {
            let value = read(icon)
            values[icon] = value
            let original = owned[icon.rawValue]
            if hidden.contains(icon.id), value.map({ $0 & MenuBarSystemIcon.shownBit != 0 }) ?? true {
                next[icon.rawValue] = value ?? Self.absent
                changes.append((icon, MenuBarSystemIcon.off))
            } else if let original, value == MenuBarSystemIcon.off {
                // A restored icon stays journaled until a later pass finds it
                // back. Any other value is the user's, and ends our claim.
                next[icon.rawValue] = original
                if !hidden.contains(icon.id) { changes.append((icon, original == Self.absent ? nil : original)) }
            }
        }
        if next != owned { try journal(next) }
        for (icon, value) in changes {
            try write(icon, value)
            values[icon] = value
        }
        return Outcome(values: values, owned: next, changed: !changes.isEmpty)
    }
}

/// Control Center's per-Mac preferences, which need no permission. It applies
/// a change as soon as it is written.
enum MenuBarSystemStore {
    private static let domain = "com.apple.controlcenter" as CFString

    static func read(_ icon: MenuBarSystemIcon) -> Int? {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        guard let value = CFPreferencesCopyValue(icon.rawValue as CFString, domain, kCFPreferencesCurrentUser,
                                                 kCFPreferencesCurrentHost) else { return nil }
        // An unknown format reads as not shown, which is never changed.
        return value as? Int ?? 0
    }

    static func write(_ icon: MenuBarSystemIcon, _ value: Int?) throws {
        CFPreferencesSetValue(icon.rawValue as CFString, value as CFNumber?, domain, kCFPreferencesCurrentUser,
                              kCFPreferencesCurrentHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        else { throw MenuBarAppList.Failure.unavailable }
    }

    /// Whether Control Center last drew the icon, for one it holds no value for.
    static func wasDrawn(_ icon: MenuBarSystemIcon) -> Bool {
        CFPreferencesCopyValue("NSStatusItem VisibleCC \(icon.rawValue)" as CFString, domain,
                               kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Bool ?? false
    }
}
