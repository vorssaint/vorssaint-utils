// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// One piece of the bar's Liquid Glass: the field, or the card under it.
///
/// The system's glass bends and colours what is behind it, which is the look,
/// but a list of small names has to stay readable over a white page as well as
/// over a black one. A thin plate between the glass and the text holds that,
/// far lighter than the one the solid panels carry, and thicker when the
/// person asks for more contrast.
struct CommandBarGlass: ViewModifier {
    static let fieldRadius: CGFloat = 26
    static let cardRadius: CGFloat = 24
    static let gap: CGFloat = 8

    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    static func plateOpacity(dark: Bool, increasedContrast: Bool) -> Double {
        if increasedContrast { return dark ? 0.62 : 0.66 }
        return dark ? 0.42 : 0.5
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }

    func body(content: Content) -> some View {
        content
            .clipShape(shape)
            .background {
                glass
                    .overlay(shape
                        .fill(colorScheme == .dark ? Color.black : Color.white)
                        .opacity(Self.plateOpacity(dark: colorScheme == .dark,
                                                   increasedContrast: contrast == .increased)))
                    .overlay(shape.strokeBorder(PanelSurface.rimHighlight(for: colorScheme), lineWidth: 0.8))
            }
    }

    @ViewBuilder private var glass: some View {
#if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            // Glass brings a soft shadow of its own past the shape. The window's
            // shadow would trace that instead of the glass, corners and all.
            Color.clear.glassEffect(.regular, in: shape).clipShape(shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
#else
        shape.fill(.ultraThinMaterial)
#endif
    }
}
