// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Picks the window that takes over when the focused one is minimized.
///
/// Left alone, macOS makes the app's next window key and orders it front, so
/// minimizing one window brings another of the same app up over whatever
/// covered it, even on a different display. The window right behind the
/// minimized one should take over instead, whichever app owns it.
enum MinimizeHandoffSupport {
    struct Window: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let frame: CGRect
    }

    /// The normal windows of a window server list, front to back.
    static func windows(from list: [[String: Any]], ownProcessID: pid_t) -> [Window] {
        list.compactMap { entry in
            guard (entry[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  (entry[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0,
                  let pid = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ownProcessID,
                  let id = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width >= 80, frame.height >= 80 else { return nil }
            return Window(id: id, pid: pid, frame: frame)
        }
    }

    /// The window to focus before `windowID` goes down, or nil when macOS can
    /// be left to it because no other window of the app could jump forward.
    /// The next window on the same display wins; the frontmost one elsewhere
    /// takes over only when that display has nothing left to show.
    static func successor(minimizing windowID: CGWindowID,
                          pid: pid_t,
                          windows: [Window],
                          displays: [CGRect]) -> Window? {
        guard let index = windows.firstIndex(where: { $0.id == windowID && $0.pid == pid }),
              windows.contains(where: { $0.pid == pid && $0.id != windowID }) else { return nil }
        let display = displayIndex(of: windows[index].frame, displays: displays)
        return windows[(index + 1)...].first { displayIndex(of: $0.frame, displays: displays) == display }
            ?? windows.first { $0.id != windowID }
    }

    /// The display showing most of the frame.
    static func displayIndex(of frame: CGRect, displays: [CGRect]) -> Int? {
        let areas = displays.map { display -> CGFloat in
            let shared = display.intersection(frame)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        guard let largest = areas.max(), largest > 0 else { return nil }
        return areas.firstIndex(of: largest)
    }

    /// Whether a menu item is the app's own ⌘M Minimize. Some apps bind ⌘M to
    /// something else (Premiere Pro exports with it), and theirs must keep it.
    static func isMinimizeItem(commandCharacter: String?,
                               modifiers: Int?,
                               identifier: String?,
                               title: String?) -> Bool {
        guard commandCharacter?.uppercased() == "M", modifiers == 0 else { return false }
        return identifier == "performMiniaturize:"
            || title?.lowercased().hasPrefix("minimi") == true
    }
}
