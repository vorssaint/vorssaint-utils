// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The Space macOS draws its menu bar in, and its own island around a pill
/// camera. The window server keeps every Space an app creates below it, so
/// the system's island shows over any window whatever its level. A window
/// that also joins this Space is ordered there by its own level, over the
/// system's island, and keeps its own Space should this one go away, as it
/// does when the menu bar's process restarts.
///
/// This Space shows over the lock screen too, so the island leaves it
/// whenever it cannot be shown. The symbols are resolved at runtime; without
/// them the island stays below the system's, as before.
final class NotchSystemIslandSpace {
    private typealias ConnectionID = UInt32
    private typealias WindowsFunction = @convention(c) (ConnectionID, CFArray, CFArray) -> Void
    private typealias CopySpacesFunction = @convention(c) (ConnectionID, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias LevelFunction = @convention(c) (ConnectionID, UInt64) -> Int32

    private struct Bridge {
        let connection: ConnectionID
        let add: WindowsFunction
        let remove: WindowsFunction
        let copySpaces: CopySpacesFunction
        let level: LevelFunction
    }

    private static let bridge: Bridge? = {
        func symbol(_ name: String) -> UnsafeMutableRawPointer? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2) /* RTLD_DEFAULT */, name)
        }
        guard let main = symbol("CGSMainConnectionID"), let add = symbol("CGSAddWindowsToSpaces"),
              let remove = symbol("CGSRemoveWindowsFromSpaces"), let copy = symbol("CGSCopySpacesForWindows"),
              let level = symbol("CGSSpaceGetAbsoluteLevel") else { return nil }
        let connection = unsafeBitCast(main, to: (@convention(c) () -> ConnectionID).self)()
        guard connection != 0 else { return nil }
        return Bridge(connection: connection,
                      add: unsafeBitCast(add, to: WindowsFunction.self),
                      remove: unsafeBitCast(remove, to: WindowsFunction.self),
                      copySpaces: unsafeBitCast(copy, to: CopySpacesFunction.self),
                      level: unsafeBitCast(level, to: LevelFunction.self))
    }()

    /// The process that draws the menu bar and the system's island.
    private static let ownerName = "MenuBarAgent"
    /// Above any level the window server lets an app give its own Space:
    /// on macOS 27 it takes 720 and quietly refuses 750, and the menu bar's
    /// Space is at 799.
    private static let systemLevelFloor: Int32 = 750
    /// Every Space a window belongs to, desktops and others alike.
    private static let allSpaces: Int32 = 0xF

    private var joined: (window: Int, space: UInt64, screen: CGRect)?

    /// Joins `window` to the system's Space on the display whose frame, in
    /// AppKit's coordinates, is `screen`. Already there, it only checks the
    /// Space is still alive, which costs no window list.
    func join(_ window: NSWindow, screen: CGRect) {
        guard let bridge = Self.bridge, window.windowNumber > 0 else { return }
        if let joined, joined.window == window.windowNumber, joined.screen == screen,
           bridge.level(bridge.connection, joined.space) >= Self.systemLevelFloor { return }
        leave()
        guard let space = Self.space(covering: screen, bridge: bridge) else { return }
        bridge.add(bridge.connection, [NSNumber(value: window.windowNumber)] as CFArray,
                   [NSNumber(value: space)] as CFArray)
        joined = (window.windowNumber, space, screen)
    }

    func leave() {
        guard let joined, let bridge = Self.bridge else { return }
        self.joined = nil
        bridge.remove(bridge.connection, [NSNumber(value: joined.window)] as CFArray,
                      [NSNumber(value: joined.space)] as CFArray)
    }

    /// The Space of the menu bar's window that covers the display, when it
    /// sits above every level an app can reach.
    private static func space(covering screen: CGRect, bridge: Bridge) -> UInt64? {
        // Window bounds start at the top left of the main display.
        let mainHeight = NSScreen.screens.first?.frame.height ?? screen.height
        let target = CGRect(x: screen.minX, y: mainHeight - screen.maxY, width: screen.width, height: screen.height)
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for window in windows where window[kCGWindowOwnerName as String] as? String == ownerName {
            guard let number = window[kCGWindowNumber as String] as? Int,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  abs(frame.minX - target.minX) < 1, abs(frame.minY - target.minY) < 1,
                  abs(frame.width - target.width) < 1, abs(frame.height - target.height) < 1 else { continue }
            let spaces = (bridge.copySpaces(bridge.connection, allSpaces, [NSNumber(value: number)] as CFArray)?
                .takeRetainedValue() as? [NSNumber]) ?? []
            if let space = spaces.map(\.uint64Value).first(where: {
                bridge.level(bridge.connection, $0) >= systemLevelFloor
            }) { return space }
        }
        return nil
    }
}
