// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// Contents of the floating shelf panel: a header (a move handle plus actions)
/// and the item tiles. Dropping onto the card adds items; the tiles themselves
/// are AppKit, so they can drag several selected items out at once.
struct ShelfView: View {
    /// The top-right button. The floating shelf closes; the docked shelf
    /// collapses to its pill instead of vanishing.
    var dismissSystemImage: String = "xmark"
    var dismissHelp: String? = nil
    var onDismiss: (() -> Void)? = nil
    /// The docked shelf shows the brand mark as a quiet watermark, so it reads
    /// as the app's own tray rather than a plain floating card.
    var brandWatermark: Bool = false

    @EnvironmentObject private var shelf: ShelfService
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clearButtonHovered = false
    /// The system share sheet points at a real view, which SwiftUI does not
    /// hand out; this invisible one sits behind the share button.
    @State private var shareAnchor = ShelfSharePickerAnchor.Anchor()
    @State private var pinButtonHovered = false
    @State private var closeButtonHovered = false
    @State private var expandedTools = false
    @StateObject private var filePreview = ShelfFilePreview()
    @AppStorage(DefaultsKey.notchFilesDragToReorder) private var dragToReorder = false
    @AppStorage(DefaultsKey.notchFilesInlineImagePreview) private var quickLookEnabled = false

    private static let panelWidth: CGFloat = 304
    private static let tileAreaHeight: CGFloat = 188
    private var text: NotchFilesStrings { FeatureStrings.notchFiles(l10n.language) }

    private var allSelected: Bool {
        !shelf.selection.isEmpty && shelf.visibleItems.allSatisfy { shelf.selection.contains($0.id) }
    }

    // Animate the whole native card from the edge. Keeping the window at
    // its final size avoids moving the drop destination during a drag.
    private var reveal: ShelfService.EdgePeekReveal? {
        brandWatermark ? shelf.dockedReveal : shelf.edgePeekReveal
    }

    var body: some View {
        let expanded = reveal?.isExpanded ?? true
        let opening = reveal?.isExpanded == true
        let spring = expanded ? Animation.spring(response: 0.40, dampingFraction: 0.9)
                              : Animation.spring(response: 0.30, dampingFraction: 1)
        let fade = expanded ? Animation.easeOut(duration: 0.22).delay(0.045)
                            : Animation.easeIn(duration: 0.11)
        VStack(alignment: .leading, spacing: 11) {
            header
            tiles
            if !shelf.items.isEmpty || shelf.canUndoFilesEdit {
                bottomBar
            }
        }
        .padding(14)
        .frame(width: Self.panelWidth)
        .opacity(expanded ? 1 : 0)
        .animation(reduceMotion || reveal == nil ? nil : fade, value: opening)
        .background(
            ZStack {
                HUDBackdrop(cornerRadius: 18)
                if brandWatermark { brandWatermarkLayer }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.white.opacity(0.12),
                              lineWidth: isDropTargeted ? 2 : 1)
        )
        .scaleEffect(expanded ? 1 : 0.16, anchor: reveal?.origin ?? .center)
        .opacity(expanded ? 1 : 0)
        .animation(reduceMotion || reveal == nil ? nil : spring, value: opening)
        .overlay(alignment: .topLeading) { topMoveHandle }
        .contentShape(Rectangle())
        .animation(.easeOut(duration: 0.15), value: isDropTargeted)
        .animation(.easeOut(duration: 0.18), value: shelf.items)
        .onHover { shelf.setPointerInsidePanel($0) }
        .onChange(of: shelf.contentRevision) {
            if let id = filePreview.itemID, !shelf.visibleItems.contains(where: { $0.id == id }) {
                filePreview.dismiss()
            }
        }
        .onChange(of: shelf.items.isEmpty) { _, empty in
            if empty {
                expandedTools = false
            }
        }
        .onChange(of: quickLookEnabled) { if !quickLookEnabled { filePreview.dismiss() } }
        .onReceive(NotificationCenter.default.publisher(for: ShelfService.willHidePanel)) { note in
            guard let window = shareAnchor.view?.window, note.object as? NSWindow === window else { return }
            expandedTools = false
            filePreview.dismiss()
        }
        .onDisappear {
            expandedTools = false
            filePreview.dismiss()
        }
    }

    private var isDropTargeted: Bool { shelf.dropTargeted }

    /// The official mark, large and faint in the corner: unmistakably ours,
    /// never loud enough to fight the tiles.
    private var brandWatermarkLayer: some View {
        BrandMark(width: 128, tint: colorScheme == .light ? Color.black : Color.white)
            .opacity(colorScheme == .light ? 0.05 : 0.08)
            .rotationEffect(.degrees(-8))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .offset(x: 34, y: 26)
            .allowsHitTesting(false)
    }

    private var header: some View {
        HStack(spacing: 7) {
            // Drag this region to move the panel; the tiles below stay free to
            // start item drags.
            HStack(spacing: 7) {
                Image(systemName: "tray.full")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !shelf.items.isEmpty {
                    Text("\(shelf.itemCount)")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.18)))
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .overlay(WindowMoveHandle())

            if !brandWatermark { pinButton }
            closeButton
        }
    }

    private var topMoveHandle: some View {
        WindowMoveHandle(acceptsDrops: true)
            .frame(width: Self.panelWidth - (brandWatermark ? 58 : 96), height: 55)
    }

    private var pinButton: some View {
        Button { shelf.togglePin() } label: {
            Image(systemName: shelf.isPinned ? "pin.fill" : "pin")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(
                    Circle().fill(shelf.isPinned
                                  ? Color.accentColor.opacity(pinButtonHovered ? 0.30 : 0.20)
                                  : Color.white.opacity(pinButtonHovered ? 0.18 : 0.11))
                )
                .overlay(
                    Circle().strokeBorder(shelf.isPinned
                                          ? Color.accentColor.opacity(0.65)
                                          : Color.white.opacity(pinButtonHovered ? 0.75 : 0.32),
                                          lineWidth: 1)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(shelf.isPinned ? Color.accentColor : Color.secondary)
        .onHover { pinButtonHovered = $0 }
        .help(shelf.isPinned ? l10n.s.shelfUnpin : l10n.s.shelfPin)
        .accessibilityLabel(shelf.isPinned ? l10n.s.shelfUnpin : l10n.s.shelfPin)
    }

    private var closeButton: some View {
        Button { (onDismiss ?? { shelf.close() })() } label: {
            Image(systemName: dismissSystemImage)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(Color.white.opacity(closeButtonHovered ? 0.18 : 0.11))
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(closeButtonHovered ? 0.75 : 0.32), lineWidth: 1)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .onHover { closeButtonHovered = $0 }
        .help(dismissHelp ?? l10n.s.menuClose)
    }

    private var bottomBar: some View {
        HStack(spacing: 6) {
            if shelf.items.isEmpty {
                // Removing the last tile leaves an immediate way back without
                // opening the disclosure first.
                Spacer(minLength: 0)
                undoButton
            } else {
                if expandedTools {
                    expandedToolsRow
                } else {
                    Text(l10n.s.shelfHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                moreButton
                shareButton
                clearButton
            }
        }
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .trailing)
    }

    /// The four quiet tools shared with the notch shelf: undo, reorder mode,
    /// select or deselect every visible tile, and inline Quick Look.
    private var expandedToolsRow: some View {
        HStack(spacing: 6) {
            undoButton
            ShelfFooterIconButton(systemImage: "arrow.up.arrow.down",
                                  tint: .accentColor,
                                  isActive: dragToReorder,
                                  title: text.dragToReorder) {
                dragToReorder.toggle()
            }
            ShelfFooterIconButton(systemImage: allSelected ? "minus.circle" : "checkmark.circle",
                                  tint: .accentColor,
                                  isActive: allSelected,
                                  title: allSelected ? FeatureStrings.clipboard(l10n.language).clearSelection : l10n.s.menuSelectAll) {
                if allSelected { shelf.clearSelection() } else { shelf.selectAllVisibleItems() }
            }
            ShelfFooterIconButton(systemImage: quickLookEnabled ? "eye.fill" : "eye",
                                  tint: .accentColor,
                                  isActive: quickLookEnabled,
                                  title: text.previewFiles + " · Quick Look") {
                quickLookEnabled.toggle()
            }
        }
        .transition(reduceMotion ? .opacity : .offset(x: 14).combined(with: .opacity))
    }

    private var undoButton: some View {
        ShelfFooterIconButton(systemImage: "arrow.uturn.backward",
                              tint: .accentColor,
                              isEnabled: shelf.canUndoFilesEdit,
                              title: l10n.s.menuUndo + " (⌘Z)") {
            shelf.standalonePanel?.makeKey()
            shelf.undoFilesEdit()
        }
    }

    private var moreButton: some View {
        ShelfFooterIconButton(systemImage: expandedTools ? "chevron.right" : "ellipsis",
                              title: expandedTools ? l10n.s.shelfCollapse : text.moreActions) {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) {
                expandedTools.toggle()
            }
        }
    }

    private var reorderBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return shape.fill(LinearGradient(colors: [Color.accentColor.opacity(0.14), Color.accentColor.opacity(0.04)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                shape.strokeBorder(Color.accentColor.opacity(0.62), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [5, 5]))
            }
            .allowsHitTesting(false)
    }

    private var shareButton: some View {
        ShelfFooterIconButton(systemImage: "square.and.arrow.up", isEnabled: shelf.hasFilesForActions,
                              title: l10n.s.shelfActionShare, action: shareAction)
            .background(ShelfSharePickerAnchor(anchor: shareAnchor))
    }

    @ViewBuilder private var clearButton: some View {
        if shelf.selection.isEmpty {
            // A borderless SwiftUI Menu shrinks its hit area to the label.
            // Anchor the native confirmation to the entire footer button.
            NotchMenuButton(title: l10n.s.shelfClearAll, items: [
                NotchMenuItem(title: l10n.s.shelfClearAll, symbol: "trash") { [shelf] in
                    shelf.standalonePanel?.makeKey()
                    shelf.removeFromFiles()
                },
                NotchMenuItem(title: l10n.s.uninstallerCancel)
            ], cornerRadius: 8) {
                ShelfFooterFace(symbol: "trash", tint: .red, hovered: clearButtonHovered)
                    .contentShape(Rectangle())
            }
            .onHover { clearButtonHovered = $0 }
            .help(l10n.s.shelfClearAll)
            .accessibilityLabel(l10n.s.shelfClearAll)
        } else {
            ShelfFooterIconButton(systemImage: "trash.fill", tint: .red,
                                  title: l10n.s.shelfRemoveSelected, action: removeSelectedAction)
        }
    }

    private var title: String {
        shelf.selection.isEmpty
            ? l10n.s.shelfTitle
            : String(format: l10n.s.shelfSelectedFormat, shelf.selection.count)
    }

    @ViewBuilder
    private var tiles: some View {
        if shelf.items.isEmpty {
            emptyState
        } else {
            ShelfTilesView(items: shelf.visibleItems,
                           contentRevision: shelf.contentRevision,
                           selection: shelf.selection,
                           expandedBatches: shelf.expandedBatches,
                           pinnedIDs: shelf.pinnedIDs,
                           revealID: shelf.revealTargetID,
                           revealSerial: shelf.addSerial,
                           dragToReorder: dragToReorder,
                           filePreviewCallback: quickLookEnabled ? { id, url in
                               filePreview.show(id: id, url: url, shelf: shelf, presenter: shelf.standalonePanel)
                           } : nil)
                .frame(height: Self.tileAreaHeight)
                .background { if dragToReorder { reorderBackground } }
        }
    }

    private var emptyState: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .foregroundStyle(.secondary.opacity(0.4))
            .frame(height: Self.tileAreaHeight)
            .overlay(
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 21))
                        .foregroundStyle(.secondary)
                    Text(l10n.s.shelfEmpty)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                }
            )
            .overlay(WindowMoveHandle(acceptsDrops: true))
    }

    private func shareAction() {
        // The share sheet needs the living files, and resolving them is disk
        // work: the service does it off the main thread and ignores a repeat
        // request while the first one is still resolving.
        let anchor = shareAnchor
        guard let origin = anchor.origin else { return }
        shelf.resolveActionFiles(.shareSheet, from: origin) { urls in
            guard !urls.isEmpty else { return }
            anchor.present(urls)
        }
    }

    private func removeSelectedAction() {
        shelf.standalonePanel?.makeKey()
        shelf.removeFromFiles(Array(shelf.selection))
    }
}

private struct ShelfFooterFace: View {
    static let width: CGFloat = 34
    static let height: CGFloat = 30
    let symbol: String
    let tint: Color
    let hovered: Bool
    var active = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(active || hovered ? tint : Color.secondary)
            .frame(width: Self.width, height: Self.height)
            .background(shape.fill(active || hovered ? tint.opacity(active ? 0.19 : 0.12) : Color.primary.opacity(0.055)))
            .overlay(shape.strokeBorder(active ? tint.opacity(0.5) : Color.primary.opacity(0.09), lineWidth: 0.75))
            .contentShape(shape)
    }
}

private struct ShelfFooterIconButton: View {
    let systemImage: String
    var tint: Color = .accentColor
    var isActive = false
    var isEnabled = true
    let title: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            ShelfFooterFace(symbol: systemImage, tint: tint, hovered: hovered && isEnabled, active: isActive)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .disabled(!isEnabled)
        .onHover { hovered = $0 }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// Hosts the invisible view the system share sheet is anchored to. SwiftUI
/// creates and owns that view, so the button reaches whichever one is on
/// screen right now through the box below.
struct ShelfSharePickerAnchor: NSViewRepresentable {
    final class Anchor {
        fileprivate weak var view: NSView?
        var origin: ShelfActionOrigin? { ShelfActionOrigin(view) }
        private let presenter = ShelfSharePresenter()

        @discardableResult
        func present(_ urls: [URL], completion: ((Bool) -> Void)? = nil) -> Bool {
            guard let view else { return false }
            return presenter.present(for: urls, from: view, completion: completion)
        }
    }

    let anchor: Anchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        anchor.view = nsView
    }
}
