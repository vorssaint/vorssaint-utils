// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A key drawn as a key cap, for the "hold this key → these modifiers"
/// diagrams on the Super key and Keyboard Layers pages.
struct KeyCapLabel: View {
    let title: String
    var symbol: String?
    var wide = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 12, weight: .medium))
        }
        // Room either side, so a long localized key name never touches the cap.
        .padding(.horizontal, wide ? 8 : 0)
        .frame(minWidth: wide ? 84 : 30, minHeight: 30)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12))
        )
    }
}

/// A modifier key cap that toggles, tinted while selected.
struct ModifierKeyCapButton: View {
    let symbol: String
    /// Shown on hover and read by VoiceOver.
    let name: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(minWidth: 30, minHeight: 30)
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected
                            ? Color.accentColor.opacity(0.14)
                            : Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(selected
                            ? Color.accentColor.opacity(0.45)
                            : Color.primary.opacity(0.1))
                )
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
