// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct BackgroundSoundGrid: View {
    let choices: [BackgroundSounds.Choice]
    let state: BackgroundSounds.State?
    let language: AppLanguage
    let play: (UInt) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 9) {
            ForEach(choices) { choice in
                let selected = choice.id == state?.selection
                let playing = selected && state?.enabled == true
                let name = choice.title(in: language.rawValue)
                let icon = Self.icon(for: choice.id)
                Button {
                    play(choice.id)
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: icon.symbol)
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(icon.color)
                            .frame(height: 26)
                        Text(name)
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 5)
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .background(selected ? Color.accentColor.opacity(0.10) : icon.color.opacity(0.07),
                                in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 1.5)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: playing ? "speaker.wave.2.fill" : "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(7)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private static func icon(for group: UInt) -> (symbol: String, color: Color) {
        switch group {
        case 2: return ("sun.max.fill", .orange)
        case 3: return ("circle.lefthalf.filled", .indigo)
        case 4: return ("water.waves", .blue)
        case 5: return ("cloud.rain.fill", .blue)
        case 6: return ("drop.fill", .cyan)
        case 7: return ("moon.stars.fill", .indigo)
        case 8: return ("flame.fill", .orange)
        case 9: return ("person.2.fill", .pink)
        case 10: return ("wind", .teal)
        case 11: return ("airplane", .blue)
        case 12: return ("ferry.fill", .teal)
        case 13: return ("bus.fill", .green)
        case 14: return ("tram.fill", .orange)
        case 15: return ("cloud.heavyrain.fill", .cyan)
        case 16: return ("moon.zzz.fill", .purple)
        default: return ("waveform", .teal)
        }
    }
}
