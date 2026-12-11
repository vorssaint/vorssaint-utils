// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// How fast a Space switch slides. The raw value is the persisted choice; the
/// velocity is the swipe speed the vendored InstantSpaceSwitcher core posts,
/// using that project's own presets. Speeds from 2000 up skip the animation.
enum InstantSpacesSpeed: String, CaseIterable, Identifiable {
    case normal, fast, faster, fastest, instant

    static let `default`: InstantSpacesSpeed = .instant

    var id: String { rawValue }

    var velocity: Double {
        switch self {
        case .normal: return 40
        case .fast: return 50
        case .faster: return 60
        case .fastest: return 80
        case .instant: return 2000
        }
    }

    /// A missing or unknown stored value reads as the default, so a settings
    /// file from a later version never leaves the feature without a speed.
    static func sanitized(_ raw: String?) -> InstantSpacesSpeed {
        raw.flatMap(InstantSpacesSpeed.init(rawValue:)) ?? .default
    }
}

/// Which macOS Spaces shortcuts the feature answers, kept apart from the
/// WindowServer and Carbon so every case can be checked without either.
enum InstantSpacesSupport {
    /// Symbolic hotkey ids for Mission Control's "Move left a space" and
    /// "Move right a space".
    static let moveLeftID: Int32 = 79
    static let moveRightID: Int32 = 81
    /// "Switch to Desktop 1" through "Switch to Desktop 16", in order: the
    /// defaults are Control-1 to Control-0 for the first ten, then
    /// Control-Option-1 to Control-Option-6.
    static let desktopIDs: ClosedRange<Int32> = 118...133

    static var shortcutIDs: Set<Int32> {
        Set([moveLeftID, moveRightID] + Array(desktopIDs))
    }

    enum Action: Equatable {
        case left
        case right
        /// Zero-based index of the Space on the display under the pointer.
        case desktop(UInt32)
    }

    static func action(for id: Int32) -> Action? {
        switch id {
        case moveLeftID: return .left
        case moveRightID: return .right
        case desktopIDs: return .desktop(UInt32(id - desktopIDs.lowerBound))
        default: return nil
        }
    }

    struct Binding: Equatable {
        let id: Int32
        let shortcut: GlobalShortcut
        let action: Action
    }

    /// The rows the feature takes from macOS and answers itself: a Spaces
    /// command that is switched on, or that the feature already holds off,
    /// with a combination a Carbon hotkey can register. The function flag a
    /// row stores for the arrows and F keys comes with the key itself; a row
    /// that needs Fn on any other key cannot be registered and stays with
    /// macOS. When two rows share a combination, the first one answers.
    static func bindings(from entries: [LiveSystemShortcut], held: Set<Int32>) -> [Binding] {
        var seen = Set<GlobalShortcut>()
        return entries.sorted { $0.id < $1.id }.compactMap { entry in
            guard let action = action(for: entry.id),
                  entry.enabled || held.contains(entry.id),
                  !entry.requiresFunctionKey
                    || entry.shortcut.syntheticEventFlags.contains(.maskSecondaryFn),
                  seen.insert(entry.shortcut).inserted
            else { return nil }
            return Binding(id: entry.id, shortcut: entry.shortcut, action: action)
        }
    }
}
