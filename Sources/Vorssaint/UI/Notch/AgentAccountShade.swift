// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Accounts of one agent keep its color, in shades, so a stack of cards or a
/// bar split between logins still reads as that agent: the first account is
/// the agent's own tint, then lighter and darker steps alternate away from it.
enum AgentAccountShade {
    /// Fraction toward white (positive) or black (negative) for each position.
    static let steps: [Double] = [0, 0.32, -0.30, 0.58, -0.50, 0.78]

    static func step(_ index: Int) -> Double {
        steps[max(0, index) % steps.count]
    }

    /// The channels of `base` moved by the position's step. Pure, so it can be
    /// checked without a screen.
    static func mixed(_ rgb: (r: Double, g: Double, b: Double), index: Int) -> (r: Double, g: Double, b: Double) {
        let amount = step(index)
        let target = amount >= 0 ? 1.0 : 0.0
        let weight = abs(amount)
        func move(_ value: Double) -> Double { value + (target - value) * weight }
        return (move(rgb.r), move(rgb.g), move(rgb.b))
    }

    static func tint(_ base: Color, index: Int) -> Color {
        guard index > 0, let color = NSColor(base).usingColorSpace(.sRGB) else { return base }
        let result = mixed((Double(color.redComponent), Double(color.greenComponent), Double(color.blueComponent)), index: index)
        return Color(red: result.r, green: result.g, blue: result.b)
    }
}
