// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// A small map of the displays: drag one to move it, drag the menu bar onto
/// another to make that one the main display. Shown only with two or more.
struct DisplayArrangementView: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var displays = DisplayArrangementService.current()
    @State private var expanded = false
    @State private var dragged: (id: CGDirectDisplayID, offset: CGSize)?
    @State private var menuBarOffset: CGSize?
    @State private var failed = false
    var height: CGFloat = 150

    private var strings: DisplayArrangementStrings { .localized(l10n.language) }

    var body: some View {
        // A stack rather than a Group, so the screen change is still heard
        // while there is only one display and nothing to show.
        VStack(alignment: .leading, spacing: 0) {
            if displays.count > 1 {
                DisclosureGroup(isExpanded: $expanded) {
                    VStack(alignment: .leading, spacing: 6) {
                        canvas
                        Text(strings.caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if failed {
                            Text(strings.failed)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    Text(strings.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .onChange(of: expanded) { _, isOpen in
                    if isOpen { reload() }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didChangeScreenParametersNotification)) { _ in reload() }
        .onAppear { reload() }
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let union = displays.reduce(CGRect.null) { $0.union($1.frame) }
            // Half the size of the whole arrangement is left free around it,
            // so there is somewhere to drag to.
            let scale = min(proxy.size.width / (union.width * 1.5), proxy.size.height / (union.height * 1.5))
            let shift = CGPoint(x: proxy.size.width / 2 - union.midX * scale,
                                y: proxy.size.height / 2 - union.midY * scale)
            ZStack(alignment: .topLeading) {
                ForEach(displays) { display in
                    tile(display, scale: scale, shift: shift)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }

    private func tile(_ display: ArrangedDisplay, scale: CGFloat, shift: CGPoint) -> some View {
        let size = CGSize(width: display.frame.width * scale, height: display.frame.height * scale)
        let moving = dragged?.id == display.id ? dragged!.offset : .zero
        return RoundedRectangle(cornerRadius: 4)
            .fill(Color.accentColor.opacity(0.22))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor.opacity(0.7)))
            .overlay(
                Text(display.name)
                    .font(.system(size: 9.5, weight: .medium))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .multilineTextAlignment(.center)
                    .padding(3)
            )
            .overlay(alignment: .top) {
                if display.isMain { menuBar(on: display, scale: scale, shift: shift) }
            }
            .contentShape(Rectangle())
            .frame(width: size.width, height: size.height)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { dragged = (display.id, $0.translation) }
                    .onEnded { move(display, by: $0.translation, scale: scale) }
            )
            .contextMenu {
                Button(strings.useAsMain) { makeMain(display.id) }
                    .disabled(display.isMain)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(display.name)
            .accessibilityAction(named: strings.useAsMain) { makeMain(display.id) }
            .offset(x: display.frame.minX * scale + shift.x + moving.width,
                    y: display.frame.minY * scale + shift.y + moving.height)
            .zIndex(dragged?.id == display.id || (menuBarOffset != nil && display.isMain) ? 1 : 0)
    }

    private func menuBar(on display: ArrangedDisplay, scale: CGFloat, shift: CGPoint) -> some View {
        Rectangle()
            .fill(Color.primary.opacity(0.65))
            .frame(height: 7)
            // A taller target than the strip that is drawn.
            .padding(.bottom, 5)
            .contentShape(Rectangle())
            .offset(menuBarOffset ?? .zero)
            .highPriorityGesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { menuBarOffset = $0.translation }
                    .onEnded { value in
                        menuBarOffset = nil
                        // Where the middle of the strip was let go, in display points.
                        let point = CGPoint(
                            x: display.frame.midX + value.translation.width / scale,
                            y: display.frame.minY + value.translation.height / scale)
                        if let target = displays.first(where: { $0.id != display.id && $0.frame.contains(point) }) {
                            makeMain(target.id)
                        }
                    }
            )
    }

    private func move(_ display: ArrangedDisplay, by translation: CGSize, scale: CGFloat) {
        dragged = nil
        guard let main = displays.first(where: \.isMain) else { return }
        let proposed = display.frame.offsetBy(dx: translation.width / scale, dy: translation.height / scale)
        let origin = DisplayArrangementSupport.snappedOrigin(
            of: proposed, among: displays.filter { $0.id != display.id }.map(\.frame), alignment: 8 / scale)
        var frames = frames
        frames[display.id] = CGRect(origin: origin, size: display.frame.size)
        apply(frames, main: main.id)
    }

    private func makeMain(_ id: CGDirectDisplayID) {
        apply(frames, main: id)
    }

    private var frames: [CGDirectDisplayID: CGRect] {
        Dictionary(uniqueKeysWithValues: displays.map { ($0.id, $0.frame) })
    }

    private func apply(_ frames: [CGDirectDisplayID: CGRect], main: CGDirectDisplayID) {
        failed = !DisplayArrangementService.apply(DisplayArrangementSupport.origins(frames, main: main))
        reload()
    }

    private func reload() {
        dragged = nil
        menuBarOffset = nil
        displays = DisplayArrangementService.current()
    }
}
