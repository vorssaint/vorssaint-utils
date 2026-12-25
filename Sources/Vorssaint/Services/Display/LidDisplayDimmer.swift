// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

/// Reads and writes the built-in display's brightness for closed-lid
/// dimming, over the same DisplayServices route `BrightnessBridge` already
/// resolves for `BrightnessService`. Only the built-in panel: an attached
/// external display is not under the lid and is left exactly as it was.
enum LidDisplayDimmer {
    /// The built-in panel while it is online. Closing the lid drops it from
    /// the active list. With another display connected it can leave the
    /// online list as well, and then this returns nil.
    static func builtInDisplayID() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    /// The built-in panel even after a closed lid has dropped it from the
    /// online list. `CGDisplayIsBuiltin` still answers for that id, so a
    /// restore can try the write before the list includes the panel again.
    static func builtInDisplayIDEvenIfOffline() -> CGDirectDisplayID? {
        if let id = builtInDisplayID() { return id }
        // An id the window server does not know returns -1, which is not a panel.
        for id: CGDirectDisplayID in 1...32 where CGDisplayIsBuiltin(id) > 0 {
            return id
        }
        return nil
    }

    static func brightness(of id: CGDirectDisplayID) -> Double? {
        guard let getBrightness = BrightnessBridge.getBrightness else { return nil }
        var value: Float = 0
        guard getBrightness(id, &value) == 0 else { return nil }
        return Double(value)
    }

    /// Nil when the panel cannot be identified or its reading failed — never
    /// a stand-in zero, which `LidDimmingSupport` would take as a literal
    /// (and wrong) brightness to save.
    static func currentBrightness() -> Double? {
        guard let id = builtInDisplayID() else { return nil }
        return brightness(of: id)
    }

    /// True only when the panel was found in the online list and the write
    /// itself reported success — never assumed from having merely asked.
    @discardableResult
    static func setBrightness(_ value: Double) -> Bool {
        guard let id = builtInDisplayID() else { return false }
        return setBrightness(value, of: id)
    }

    static func setBrightness(_ value: Double, of id: CGDirectDisplayID) -> Bool {
        guard let setBrightness = BrightnessBridge.setBrightness else { return false }
        return setBrightness(id, Float(value)) == 0
    }
}
