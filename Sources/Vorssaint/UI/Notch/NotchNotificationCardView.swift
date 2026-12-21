// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// What the card window shows and whether it is on its way in or out.
final class NotchNotificationCardModel: ObservableObject {
    @Published var item: NotchSystemNotification?
    @Published var style = NotchNotificationStyle.card
    @Published var presented = false
    @Published var hovering = false
    /// Restarts the corner card's time line for each message.
    @Published var shownAt = Date()
    var duration = NotchNotificationCardLayout.duration
}

/// A mirrored message drawn unlike the system banner. Below the island it is
/// as black as the island, as if the island had let the message down; in the
/// corner it is a dark glass card with a lit edge and a line that runs out
/// with the time it stays.
struct NotchNotificationCardView: View {
    @ObservedObject var model: NotchNotificationCardModel
    @ObservedObject private var l10n = L10n.shared
    let open: () -> Void
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var corner: Bool { model.style == .corner }
    private var radius: CGFloat { corner ? 18 : 24 }

    var body: some View {
        Group {
            if let item = model.item {
                card(item)
                    .id(item.id)
            }
        }
        .frame(width: NotchNotificationCardLayout.width(for: model.style))
        .padding(corner ? 14 : 12)
        .opacity(model.presented ? 1 : 0)
        .scaleEffect(model.presented || reduceMotion ? 1 : (corner ? 0.98 : 0.86),
                     anchor: corner ? .trailing : .top)
        .offset(x: model.presented || reduceMotion || !corner ? 0 : 28,
                y: model.presented || reduceMotion || corner ? 0 : -18)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.42, bounce: corner ? 0.12 : 0.22),
                   value: model.presented)
    }

    private func card(_ item: NotchSystemNotification) -> some View {
        let content = item.content
        return HStack(alignment: .top, spacing: 12) {
            NotchNotificationAppIcon(app: content.app, size: corner ? 34 : 32)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(content.app.isEmpty ? content.compactTitle : content.app)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .textCase(corner ? .uppercase : nil)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(item.received, format: .dateTime.hour().minute())
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.45))
                        .opacity(model.hovering ? 0 : 1)
                }
                if !content.title.isEmpty, !content.app.isEmpty {
                    Text(content.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
                if !content.compactDetail.isEmpty {
                    Text(content.compactDetail)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, corner ? 18 : 16)
        .padding(.trailing, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background)
        .overlay(alignment: .topTrailing) { closeButton }
        .overlay(alignment: .bottom) { if corner { timeLine } }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(border)
        .shadow(color: .black.opacity(corner ? 0.45 : 0.35), radius: corner ? 18 : 14, y: corner ? 8 : 6)
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onTapGesture(perform: open)
        .onHover { model.hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(content.accessibilityText)
    }

    @ViewBuilder private var background: some View {
        if corner {
            ZStack(alignment: .leading) {
                LinearGradient(colors: [Color(white: 0.13), Color(white: 0.06)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // The lit edge on the leading side is this card's own mark.
                LinearGradient(colors: [Color(red: 0.36, green: 0.78, blue: 1), Color(red: 0.62, green: 0.45, blue: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: 4)
            }
        } else {
            Color.black
        }
    }

    @ViewBuilder private var border: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if corner {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        } else {
            shape.strokeBorder(.white.opacity(0.09), lineWidth: 1)
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 18, height: 18)
                .background(.white.opacity(0.14), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(10)
        .opacity(model.hovering ? 1 : 0)
        .accessibilityLabel(FeatureStrings.notchNotificationStyle(l10n.language).close)
    }

    /// Runs out with the time the card stays; hovering holds it full.
    private var timeLine: some View {
        TimelineView(.animation(paused: model.hovering || !model.presented)) { context in
            let elapsed = context.date.timeIntervalSince(model.shownAt)
            let left = model.hovering ? 1 : max(0, 1 - elapsed / max(model.duration, 0.1))
            GeometryReader { proxy in
                Capsule()
                    .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.78, blue: 1), Color(red: 0.62, green: 0.45, blue: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: proxy.size.width * left, height: 2)
                    .opacity(0.8)
            }
            .frame(height: 2)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 6)
        .accessibilityHidden(true)
    }
}
