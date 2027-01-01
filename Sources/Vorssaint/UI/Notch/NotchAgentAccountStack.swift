// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// One card holding a page for each account of an agent. The accounts behind
/// the page in view peek out from its edge in their own shade of the agent's
/// color, and a two-finger swipe over the card, or a click on a dot, steps to the next.
struct NotchAgentAccountStack<Content: View>: View {
    let count: Int
    let tint: Color
    @ViewBuilder let content: (Int) -> Content
    @State private var page = 0
    @State private var direction = 1

    /// How far each card behind shows past the one in front.
    private static var peek: CGFloat { 6 }

    private var current: Int { min(page, max(0, count - 1)) }
    private var behind: Int { min(2, count - 1) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach((1...max(1, behind)).reversed(), id: \.self) { depth in
                if depth <= behind {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AgentAccountShade.tint(tint, index: (current + depth) % count).opacity(0.30))
                        .padding(.leading, CGFloat(depth) * Self.peek)
                        .padding(.vertical, CGFloat(behind - depth + 1) * 2)
                }
            }
            content(current)
                .id(current)
                .padding(.trailing, CGFloat(behind) * Self.peek)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: CGFloat(direction) * 18)),
                                        removal: .opacity))
        }
        .overlay(alignment: .bottomTrailing) {
            dots.padding(.trailing, CGFloat(behind) * Self.peek + 8).padding(.bottom, 5)
        }
        .background(NotchAgentAccountSwipe { move in step(-move) })
        .onChange(of: count) { _, now in if page >= now { page = max(0, now - 1) } }
        .accessibilityElement(children: .contain)
        .accessibilityHint("\(count) accounts. Swipe left or right to see the others.")
    }

    private var dots: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { index in
                Button { go(to: index) } label: {
                    Circle()
                        .fill(AgentAccountShade.tint(tint, index: index).opacity(index == current ? 1 : 0.45))
                        .frame(width: 5, height: 5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Account \(index + 1) of \(count)")
            }
        }
    }

    /// A swipe toward the next account carries -1, as with the charts.
    private func step(_ move: Int) {
        go(to: (current + move + count) % count)
    }

    private func go(to index: Int) {
        guard index != current else { return }
        direction = index > current ? 1 : -1
        withAnimation(.smooth(duration: 0.25)) { page = index }
    }
}
