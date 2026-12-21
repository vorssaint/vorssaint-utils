// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum InstantSpacesTests {
    /// A row as the WindowServer reports it: Carbon modifier bits, decoded the
    /// way `SymbolicHotKeys` decodes the live table.
    static func row(_ id: Int32, key: Int64, modifiers: UInt32, enabled: Bool = true) -> LiveSystemShortcut {
        LiveSystemShortcut(id: id, keyCode: key,
                           flags: SpaceHopSupport.eventFlags(fromCarbonModifiers: modifiers),
                           enabled: enabled)
    }

    static func run(_ suite: TestSuite) {
        speeds(suite)
        actions(suite)
        bindings(suite)
        preferences(suite)
    }

    static func speeds(_ suite: TestSuite) {
        suite.expect(InstantSpacesSpeed.sanitized(nil) == .instant
                && InstantSpacesSpeed.sanitized("warp") == .instant
                && InstantSpacesSpeed.sanitized("faster") == .faster,
               "a missing or unknown stored speed reads as Instant, and a known one is kept")
        // The core keeps its full-speed fling from 2000 up and passes anything
        // slower through to the Dock, so only Instant may reach that line.
        let slower = InstantSpacesSpeed.allCases.filter { $0 != .instant }.map(\.velocity)
        suite.expect(InstantSpacesSpeed.instant.velocity >= 2000
                && slower.allSatisfy { $0 > 0 && $0 < 2000 }
                && slower == slower.sorted() && Set(slower).count == slower.count,
               "only Instant skips the slide; every slower speed is distinct and ordered from slowest")
    }

    static func actions(_ suite: TestSuite) {
        suite.expect(InstantSpacesSupport.action(for: 79) == .left
                && InstantSpacesSupport.action(for: 81) == .right,
               "Move left and Move right a space map to one-step moves")
        suite.expect(InstantSpacesSupport.action(for: 118) == .desktop(0)
                && InstantSpacesSupport.action(for: 127) == .desktop(9)
                && InstantSpacesSupport.action(for: 128) == .desktop(10)
                && InstantSpacesSupport.action(for: 133) == .desktop(15),
               "Switch to Desktop 1 to 16 map to zero-based Space indices")
        suite.expect(InstantSpacesSupport.action(for: 80) == nil
                && InstantSpacesSupport.action(for: 82) == nil
                && InstantSpacesSupport.action(for: 117) == nil
                && InstantSpacesSupport.action(for: 134) == nil
                && InstantSpacesSupport.action(for: 32) == nil,
               "moving a window to a Space, Mission Control itself and neighbouring ids are left to macOS")
        suite.expect(InstantSpacesSupport.shortcutIDs.count == 18
                && InstantSpacesSupport.shortcutIDs.allSatisfy { InstantSpacesSupport.action(for: $0) != nil },
               "every id the feature reads is one it can answer")
    }

    static func bindings(_ suite: TestSuite) {
        // macOS stores Control-arrow with the function bit the arrow keys carry.
        let left = row(79, key: 123, modifiers: 0x840000)
        let right = row(81, key: 124, modifiers: 0x840000)
        let desktop1 = row(118, key: 18, modifiers: 0x40000)
        let resolved = InstantSpacesSupport.bindings(from: [right, desktop1, left], held: [])
        suite.expect(resolved.map(\.id) == [79, 81, 118]
                && resolved.map(\.action) == [.left, .right, .desktop(0)],
               "the default Control-arrow and Control-number rows are answered, in id order")
        suite.expect(resolved.first?.shortcut.carbonModifiers == UInt32(0x1000)
                && resolved.first?.shortcut.carbonKeyCode == 123,
               "Control-Left registers as plain Control plus the arrow, without the stored function bit")

        let off = row(119, key: 19, modifiers: 0x40000, enabled: false)
        suite.expect(InstantSpacesSupport.bindings(from: [off], held: []).isEmpty,
               "a Switch to Desktop row switched off in System Settings is not taken")
        suite.expect(InstantSpacesSupport.bindings(from: [off], held: [119]).map(\.id) == [119],
               "a row the feature itself holds off stays answered when shortcuts are read again")

        let fnLetter = row(120, key: 0, modifiers: 0x840000)
        suite.expect(InstantSpacesSupport.bindings(from: [fnLetter], held: []).isEmpty,
               "a row that needs Fn on an ordinary key stays with macOS, since a hotkey cannot ask for Fn")

        let clash = row(81, key: 123, modifiers: 0x840000)
        suite.expect(InstantSpacesSupport.bindings(from: [clash, left], held: []).map(\.id) == [79],
               "two rows on one combination answer once, for the first row")

        let unrelated = row(32, key: 126, modifiers: 0x840000)
        suite.expect(InstantSpacesSupport.bindings(from: [unrelated], held: [32]).isEmpty,
               "rows outside the Spaces commands are never taken")
    }

    static func preferences(_ suite: TestSuite) {
        let registered = Defaults.registeredDefaults
        suite.expect(registered[DefaultsKey.instantSpacesEnabled] as? Bool == false
                && registered[DefaultsKey.instantSpacesTrackpad] as? Bool == false
                && InstantSpacesSpeed.sanitized(registered[DefaultsKey.instantSpacesSpeed] as? String) == .instant
                && registered[DefaultsKey.instantSpacesSpeed] as? String == InstantSpacesSpeed.instant.rawValue
                && registered[DefaultsKey.panelControlInstantSpaces] as? Bool == true,
               "Instant Space switching is opt-in, starts at Instant, leaves the trackpad alone and shows in the panel")
        let backupKeys = SettingsBackupSupport.exportKeys()
        suite.expect([DefaultsKey.instantSpacesEnabled, DefaultsKey.instantSpacesSpeed,
                      DefaultsKey.instantSpacesTrackpad, DefaultsKey.panelControlInstantSpaces]
                        .allSatisfy(backupKeys.contains),
               "Instant Space switching preferences travel with the settings backup")
        suite.expect(AppFeature.instantSpaces.installedByDefault == false
                && AppFeature.instantSpaces.group == .windowsDock
                && AppFeature.instantSpaces.permissions == [.accessibility]
                && AppFeature.instantSpaces.enabledKeys == [DefaultsKey.instantSpacesEnabled],
               "Instant Space switching ships uninstalled, sits with Windows and Dock, and asks only for Accessibility")
    }
}
