// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

extension ColorValue {
    /// Nil for a color that has no sRGB form, such as a pattern.
    init?(_ color: NSColor) {
        guard let converted = color.usingColorSpace(.sRGB) else { return nil }
        self.init(red: Double(converted.redComponent), green: Double(converted.greenComponent),
                  blue: Double(converted.blueComponent), alpha: Double(converted.alphaComponent))
    }

    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }
}

extension Binding where Value == Color {
    /// What a color picker needs to edit a color setting.
    init(stored hex: Binding<String>, fallback: String) {
        self.init {
            ColorValue(stored: hex.wrappedValue, fallback: fallback).color
        } set: { color in
            guard let value = ColorValue(NSColor(color)) else { return }
            hex.wrappedValue = value.storedHex
        }
    }
}
