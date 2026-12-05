// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// How strongly a selected row is filled, kept out of the view so the weight
/// each surface gives it can be checked without a window.
///
/// The window's own surface takes a soft tint. The island's solid black eats
/// it, so the island gets enough of the row's own colour to read as selected
/// at a glance. A destructive row keeps its red at the same weight there
/// instead of falling back to the window's fainter fill, which disappears on
/// black; the row's colour, not the fill's strength, carries the meaning.
enum CommandBarSelectionStyle {
    /// The share of the row's own colour laid under the selected row.
    static func fillOpacity(isDestructive: Bool, presentation: CommandBarPresentation) -> Double {
        guard presentation == .island else { return isDestructive ? 0.12 : 0.14 }
        return 0.30
    }
}
