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
    var docked = false

    @EnvironmentObject private var shelf: ShelfService
    @ObservedObject private var l10n = L10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clearButtonHovered = false
    /// The system share sheet points at a real view, which SwiftUI does not
    /// hand out; this invisible one sits behind the share button.
    @State private var shareAnchor = ShelfSharePickerAnchor.Anchor()
    @State private var moreHovered = false
    @State private var expandedTools = false
    @StateObject private var filePreview = ShelfFilePreview()
    @AppStorage(DefaultsKey.notchFilesDragToReorder) private var dragToReorder = false
    @AppStorage(DefaultsKey.notchFilesInlineImagePreview) private var quickLookEnabled = false

    private static let panelWidth: CGFloat = 304
    private static let tileAreaHeight = 2 * (ShelfTilesView.tileSize.height + ShelfTilesView.inset) + ShelfTilesView.spacing
    private var text: NotchFilesStrings { FeatureStrings.notchFiles(l10n.language) }

    // Animate the whole native card from the edge. Keeping the window at
    // its final size avoids moving the drop destination during a drag.
    private var reveal: ShelfService.EdgePeekReveal? {
        docked ? shelf.dockedReveal : shelf.edgePeekReveal
    }

    var body: some View {
        let expanded = reveal?.isExpanded ?? true
        let opening = reveal?.isExpanded == true
        let spring = expanded ? Animation.spring(response: 0.40, dampingFraction: 0.9)
                              : Animation.spring(response: 0.30, dampingFraction: 1)
        let fade = expanded ? Animation.easeOut(duration: 0.22).delay(0.045)
                            : Animation.easeIn(duration: 0.11)
        VStack(alignment: .leading, spacing: 8) {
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
        .background(HUDBackdrop(cornerRadius: 18))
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
        .onChange(of: shelf.items.isEmpty) { if shelf.items.isEmpty { expandedTools = false } }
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

    private var header: some View {
        let sorting = dragToReorder && !shelf.items.isEmpty
        return HStack(spacing: 7) {
            // Drag this region to move the panel; the tiles below stay free to
            // start item drags.
            HStack(spacing: 7) {
                Image(systemName: sorting ? "arrow.up.arrow.down" : "tray")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 18, height: 20)
                    .foregroundStyle(sorting ? Color.accentColor : .secondary)
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: sorting)
                    .accessibilityLabel(text.dragToReorder)
                    .accessibilityHidden(!sorting)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !shelf.items.isEmpty && shelf.selection.isEmpty {
                    Text("\(shelf.itemCount)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 16)
                        .background(.primary.opacity(0.07), in: Capsule())
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .overlay(WindowMoveHandle())

            if !docked {
                ShelfFooterIconButton(systemImage: shelf.isPinned ? "pin.fill" : "pin",
                                      isActive: shelf.isPinned, width: 30,
                                      title: shelf.isPinned ? l10n.s.shelfUnpin : l10n.s.shelfPin) {
                    shelf.togglePin()
                }
            }
            ShelfFooterIconButton(systemImage: dismissSystemImage, tint: .primary, width: 30,
                                  title: dismissHelp ?? l10n.s.menuClose, action: onDismiss ?? { shelf.close() })
        }
    }

    private var topMoveHandle: some View {
        WindowMoveHandle(acceptsDrops: true)
            .frame(width: Self.panelWidth - (docked ? 58 : 96), height: 52)
            .help(dragToReorder && !shelf.items.isEmpty ? text.dragToReorder : l10n.s.shelfHint)
    }

    private var bottomBar: some View {
        HStack(spacing: 6) {
            if shelf.items.isEmpty {
                Spacer(minLength: 0)
                undoButton
            } else {
                moreButton
                if expandedTools {
                    expandedToolsRow
                } else {
                    Spacer(minLength: 0)
                }
                shareButton
                clearButton
            }
        }
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .trailing)
        .overlay(alignment: .top) {
            Divider().offset(y: -4).allowsHitTesting(false)
        }
    }

    /// The four quiet tools shared with the notch shelf: undo, reorder mode,
    /// select or deselect every visible tile, and inline Quick Look.
    private var expandedToolsRow: some View {
        let allSelected = shelf.allVisibleItemsSelected
        return HStack(spacing: 6) {
            undoButton
            ShelfFooterIconButton(systemImage: "arrow.up.arrow.down",
                                  isActive: dragToReorder,
                                  title: text.dragToReorder) {
                dragToReorder.toggle()
            }
            ShelfFooterIconButton(systemImage: allSelected ? "minus.circle" : "checkmark.circle",
                                  isActive: allSelected,
                                  title: allSelected ? FeatureStrings.clipboard(l10n.language).clearSelection : l10n.s.menuSelectAll) {
                shelf.toggleVisibleSelection()
            }
            ShelfFooterIconButton(systemImage: quickLookEnabled ? "eye.fill" : "eye",
                                  isActive: quickLookEnabled,
                                  title: text.previewFiles + " · Quick Look") {
                quickLookEnabled.toggle()
            }
        }
        .overlay(alignment: .trailing) {
            Divider().frame(height: 14).offset(x: 3).allowsHitTesting(false)
        }
        .transition(reduceMotion ? .opacity : .offset(x: -10).combined(with: .opacity))
    }

    private var undoButton: some View {
        ShelfFooterIconButton(systemImage: "arrow.uturn.backward",
                              isEnabled: shelf.canUndoFilesEdit,
                              title: l10n.s.menuUndo + " (⌘Z)") {
            shelf.standalonePanel?.makeKey()
            shelf.undoFilesEdit()
        }
    }

    private var moreButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) {
                expandedTools.toggle()
            }
        } label: {
            HStack(spacing: 0) {
                ShelfFooterFace(symbol: expandedTools ? "chevron.left" : "ellipsis",
                                tint: .primary, hovered: moreHovered)
                if !expandedTools {
                    Text(text.moreActions)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(moreHovered ? .primary : .secondary)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { moreHovered = $0 }
        .help(expandedTools ? l10n.s.shelfCollapse : text.moreActions)
        .accessibilityLabel(expandedTools ? l10n.s.shelfCollapse : text.moreActions)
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
            ShelfTilesView(shelf: shelf, dragToReorder: dragToReorder,
                           filePreviewCallback: quickLookEnabled ? { id, url in
                               filePreview.show(id: id, url: url, shelf: shelf, presenter: shelf.standalonePanel)
                           } : nil)
                .frame(height: Self.tileAreaHeight)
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
    let symbol: String
    let tint: Color
    let hovered: Bool
    var active = false
    var width: CGFloat = 34

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(active || hovered ? tint : Color.primary.opacity(0.65))
            .frame(width: width, height: 30)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(hovered ? 0.10 : (active ? 0.055 : 0)))
            }
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.13), value: hovered)
    }
}

private struct ShelfFooterIconButton: View {
    let systemImage: String
    var tint: Color = .accentColor
    var isActive = false
    var isEnabled = true
    var width: CGFloat = 34
    let title: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            ShelfFooterFace(symbol: systemImage, tint: tint, hovered: hovered && isEnabled,
                            active: isActive, width: width)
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
