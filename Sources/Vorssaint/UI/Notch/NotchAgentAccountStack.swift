// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// One card holding a page for each account of an agent, drawn like any other
/// card. Dots in each account's shade of the agent's color show the pages, and
/// a two-finger swipe over the card, or a click on a dot, steps to the next.
struct NotchAgentAccountStack<Content: View>: View {
    let count: Int
    let tint: Color
    @ViewBuilder let content: (Int) -> Content
    @State private var page = 0
    @State private var direction = 1

    private var current: Int { min(page, max(0, count - 1)) }

    var body: some View {
        // One card like its neighbours: no tinted cards peeking behind it, which
        // framed it in a slab of colour. The dots say there are more.
        ZStack(alignment: .topLeading) {
            content(current)
                .id(current)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: CGFloat(direction) * 18)),
                                        removal: .opacity))
        }
        .overlay(alignment: .bottom) {
            dots.padding(.bottom, 6)
        }
        .background(NotchAgentSwipe { move in step(-move) })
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
