// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// The page: a map of every connected display, scaled into the island's
/// page box by `NotchDisplayArrangementService`. Each tile can be dragged to
/// reposition the real display (committed once, on drop) and carries a
/// quiet-list toggle so a particular display's connection stops auto-opening
/// the island.
struct NotchDisplayArrangementView: View {
    let size: CGSize
    @ObservedObject private var service = NotchDisplayArrangementService.shared
    @ObservedObject private var l10n = L10n.shared
    /// Settings renders this same live view, read-only, to preview the
    /// feature — `pageVisible`/hover must stay no-ops there, since they
    /// drive the real island's own auto-open countdown, not anything the
    /// preview owns.
    @Environment(\.notchSettingsPreview) private var preview
    private var text: NotchDisplayArrangementStrings { FeatureStrings.notchDisplayArrangement(l10n.language) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(service.tiles, id: \.id) { tile in
                NotchDisplayArrangementTile(tile: tile, text: text)
            }
        }
        // Tile positions are computed against `service.mapBoxSize`, which
        // can be smaller than the page area the island actually allots
        // (`size`) — the outer frame centers that box in the extra room
        // rather than leaving the tiles pinned to the top-left corner of a
        // larger area they were never laid out for.
        .frame(width: service.mapBoxSize.width, height: service.mapBoxSize.height, alignment: .topLeading)
        .coordinateSpace(name: "displayArrangementMap")
        .frame(width: size.width, height: size.height, alignment: .center)
        .onHover { inside in
            guard !preview else { return }
            if inside { service.pointerEntered() } else { service.pointerExited() }
        }
        .onAppear {
            service.pageSize = size
            guard !preview else { return }
            service.pageVisible = true
        }
        .onDisappear { if !preview { service.pageVisible = false } }
        .onChange(of: size) { _, newSize in service.pageSize = newSize }
    }
}

/// One display, drawn at its scaled frame and draggable within the map; the
/// drag only moves this tile live, the real display repositions on drop.
private struct NotchDisplayArrangementTile: View {
    let tile: DisplayArrangementSupport.ArrangementTile
    let text: NotchDisplayArrangementStrings
    @ObservedObject private var service = NotchDisplayArrangementService.shared
    @State private var dragging = false
    /// The tile's own frame origin as of the drag's first frame; translation
    /// is added to this rather than to the raw pointer location, so the tile
    /// moves with the cursor instead of snapping its origin under it.
    @State private var dragStartOrigin: CGPoint = .zero

    private var isQuiet: Bool { service.isQuiet(tile.id) }

    private var displayLabel: String {
        guard let nickname = service.nickname(for: tile.id) else { return service.name(for: tile.id) }
        return "\(service.name(for: tile.id)), \(nickname)"
    }

    var body: some View {
        // The background and its label collapse into one VoiceOver element;
        // the quiet toggle is overlaid after that collapse so it stays its
        // own reachable element instead of disappearing into the tile.
        let box = RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(.white.opacity(dragging ? 0.18 : 0.1))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(.white.opacity(0.25), lineWidth: 1)
            }
            .overlay {
                VStack(spacing: 1) {
                    Text(service.name(for: tile.id))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                    if let nickname = service.nickname(for: tile.id) {
                        Text(nickname)
                            .font(.system(size: 9, weight: .regular))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text.tileAccessibilityLabel(displayLabel))

        box
            .overlay(alignment: .topTrailing) { quietButton }
            .overlay(alignment: .topLeading) { mainButton }
            .frame(width: max(tile.frame.width, 1), height: max(tile.frame.height, 1))
            .position(x: tile.frame.midX, y: tile.frame.midY)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("displayArrangementMap"))
                    .onChanged { value in
                        if !dragging {
                            dragging = true
                            dragStartOrigin = tile.frame.origin
                            service.beginDrag(tile.id)
                        }
                        let newOrigin = CGPoint(x: dragStartOrigin.x + value.translation.width,
                                                 y: dragStartOrigin.y + value.translation.height)
                        service.updateDrag(tile.id, to: newOrigin)
                    }
                    .onEnded { _ in
                        dragging = false
                        service.endDrag(tile.id)
                    }
            )
    }

    /// Checkbox marking which display has the menu bar. Checked for exactly
    /// one tile at a time — `tile.isMain` comes straight from that screen's
    /// live CoreGraphics origin, so this never drifts from reality the way
    /// a separately-stored choice could.
    private var mainButton: some View {
        Button {
            service.setMain(tile.id)
        } label: {
            Image(systemName: tile.isMain ? "checkmark.square.fill" : "square")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(tile.isMain ? 0.95 : 0.55))
                .frame(width: 18, height: 18)
                .background(.black.opacity(0.25), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(3)
        .disabled(tile.isMain)
        .help(tile.isMain ? text.mainScreenIsMain : text.mainScreenMake)
        .accessibilityLabel(tile.isMain ? text.mainScreenIsMain : text.mainScreenMake)
    }

    private var quietButton: some View {
        Button {
            service.toggleQuiet(tile.id)
        } label: {
            Image(systemName: isQuiet ? "bell.slash.fill" : "bell.slash")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.white.opacity(isQuiet ? 0.95 : 0.55))
                .frame(width: 18, height: 18)
                .background(.black.opacity(0.25), in: Circle())
        }
        .buttonStyle(.plain)
        .padding(3)
        .help(isQuiet ? text.quietListRemove : text.quietListAdd)
        .accessibilityLabel(isQuiet ? text.quietListRemove : text.quietListAdd)
    }
}
