// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics

/// Pure decisions behind the display mode picker: which displays can mirror
/// the built-in panel, which mode one is in, and the transaction that reaches
/// the chosen mode. No CoreGraphics display calls of its own, so the tests
/// cover every case without touching a real display.
enum DisplayMirroringSupport {
    enum Mode: Hashable {
        /// The display keeps its own desktop, outside any mirror set.
        case extended
        /// The display duplicates the built-in panel.
        case mirrorBuiltIn
    }

    struct Display: Equatable {
        let id: CGDirectDisplayID
        let isBuiltIn: Bool
        let isActive: Bool
        /// The display this one mirrors now, or nil when it has a picture of
        /// its own.
        let mirrorsDisplayID: CGDirectDisplayID?
    }

    /// What one choice changes: the display to configure and the display it
    /// must mirror, where `kCGNullDirectDisplay` ends mirroring.
    struct Plan: Equatable {
        let display: CGDirectDisplayID
        let master: CGDirectDisplayID
    }

    /// The built-in panel an external display can mirror: connected and on,
    /// and not itself following another display.
    static func builtInSource(in displays: [Display]) -> Display? {
        displays.first { $0.isBuiltIn && $0.isActive && $0.mirrorsDisplayID == nil }
    }

    /// The modes offered for one display. Only an active external display
    /// with a built-in panel to mirror has a choice. A display mirroring a
    /// different monitor is left alone: its row names a mode this picker
    /// cannot show, and picking that same mode would change nothing.
    static func choices(for display: Display, in displays: [Display]) -> [Mode] {
        guard !display.isBuiltIn, display.isActive,
              let source = builtInSource(in: displays) else { return [] }
        if let mirrored = display.mirrorsDisplayID, mirrored != source.id { return [] }
        return [.extended, .mirrorBuiltIn]
    }

    /// The mode a display is in now.
    static func mode(of display: Display, in displays: [Display]) -> Mode {
        guard let source = builtInSource(in: displays),
              display.mirrorsDisplayID == source.id else { return .extended }
        return .mirrorBuiltIn
    }

    /// The transaction that reaches `mode`, or nil when the display is
    /// already there or the choice is not offered for it.
    static func plan(for mode: Mode, display: Display, in displays: [Display]) -> Plan? {
        guard choices(for: display, in: displays).contains(mode) else { return nil }
        switch mode {
        case .mirrorBuiltIn:
            guard let source = builtInSource(in: displays),
                  display.mirrorsDisplayID != source.id else { return nil }
            return Plan(display: display.id, master: source.id)
        case .extended:
            guard display.mirrorsDisplayID != nil else { return nil }
            return Plan(display: display.id, master: kCGNullDirectDisplay)
        }
    }
}
