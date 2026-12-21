// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// A small drawn screen that shows where a style puts a message: beside the
/// camera, on a card hanging below it, or on a glass card in the corner.
/// Drawn rather than captured, so it follows the theme and every language.
struct NotchNotificationStylePreview: View {
    let style: NotchNotificationStyle
    let title: String
    let selected: Bool
    let select: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private static let accent = LinearGradient(colors: [Color(red: 0.36, green: 0.78, blue: 1),
                                                        Color(red: 0.62, green: 0.45, blue: 1)],
                                               startPoint: .top, endPoint: .bottom)

    var body: some View {
        Button(action: select) {
            VStack(spacing: 8) {
                screen
                    .frame(height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : .white.opacity(0.08), lineWidth: selected ? 2 : 1))
                    .overlay(alignment: .topLeading) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 15))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .padding(6)
                        }
                    }
                    .shadow(color: .black.opacity(selected ? 0.3 : 0.15), radius: selected ? 8 : 4, y: 3)
                    .scaleEffect(hovering && !reduceMotion ? 1.02 : 1)
                Text(title)
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: hovering)
        .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: selected)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var screen: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.16, green: 0.2, blue: 0.38), Color(red: 0.36, green: 0.22, blue: 0.42)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Rectangle().fill(.white.opacity(0.12)).frame(height: 12)
                // An app window below gives the screen its scale.
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(.white.opacity(0.07))
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.06)).frame(height: 9) }
                    .frame(width: width * 0.7, height: 50)
                    .padding(.top, 46)
                switch style {
                case .island:
                    HStack(spacing: 5) {
                        appDot(9)
                        lines(widths: [width * 0.12], height: 3.5)
                        Spacer(minLength: 0)
                        lines(widths: [width * 0.18], height: 3, opacity: 0.6)
                    }
                    .padding(.horizontal, 9)
                    .frame(width: width * 0.7, height: 16)
                    .background(Color.black, in: Capsule())
                case .card:
                    notch(width: width)
                    message(width: width * 0.62)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.1)))
                        .padding(.top, 18)
                case .corner:
                    notch(width: width)
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        message(width: width * 0.56)
                            .background(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.07)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(alignment: .leading) { Self.accent.frame(width: 2) }
                            .overlay(alignment: .bottom) {
                                Capsule().fill(Self.accent).frame(height: 1.5).padding(.horizontal, 7).padding(.bottom, 2)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.2)))
                    }
                    .padding(.top, 18)
                    .padding(.trailing, 6)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func notch(width: CGFloat) -> some View {
        Capsule().fill(Color.black).frame(width: width * 0.26, height: 15)
    }

    private func message(width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 6) {
            appDot(13)
            VStack(alignment: .leading, spacing: 4) {
                lines(widths: [width * 0.3], height: 4)
                lines(widths: [width * 0.55, width * 0.4], height: 3, opacity: 0.55)
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(width: width)
    }

    private func appDot(_ size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.2, green: 0.62, blue: 0.98), Color(red: 0.13, green: 0.45, blue: 0.86)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
    }

    private func lines(widths: [CGFloat], height: CGFloat, opacity: Double = 0.9) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(widths.enumerated()), id: \.offset) { _, width in
                Capsule().fill(.white.opacity(opacity)).frame(width: width, height: height)
            }
        }
    }
}
