// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// The floating list. It never takes focus, so the app in front stays the one
/// the shortcuts belong to.
final class CheatSheetPanel {
    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(groups: [CheatSheetGroup], app: NSRunningApplication,
              onSelect: @escaping (CheatSheetItem) -> Void) {
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })
                ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let area = screen.visibleFrame.insetBy(dx: 24, dy: 24)
        let layout = CheatSheetLayout.fitting(groups, in: area.size)
        let size = layout.size

        let panel = self.panel ?? makePanel()
        self.panel = panel
        let host = FirstMouseHostingView(rootView: CheatSheetView(
            appName: app.localizedName ?? "", icon: app.icon, layout: layout, onSelect: onSelect))
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(CGRect(x: (area.midX - size.width / 2).rounded(),
                              y: (area.midY - size.height / 2).rounded(),
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        panel.orderOut(nil)
        panel.contentView = nil
    }

    private func makePanel() -> NSPanel {
        let panel = OverlayPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }

    private final class FirstMouseHostingView: NSHostingView<CheatSheetView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

struct CheatSheetView: View {
    let appName: String
    let icon: NSImage?
    let layout: CheatSheetLayout
    let onSelect: (CheatSheetItem) -> Void

    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8 * layout.scale) {
                if let icon {
                    Image(nsImage: icon).resizable().frame(width: 24 * layout.scale, height: 24 * layout.scale)
                }
                Text(appName).font(.system(size: 13 * layout.scale, weight: .semibold)).lineLimit(1)
            }
            .frame(height: layout.titleHeight, alignment: .top)
            if layout.columns.isEmpty {
                Text(FeatureStrings.cheatSheet(l10n.language).empty)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: layout.columnSpacing) {
                        ForEach(layout.columns.indices, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(layout.columns[index]) { row in
                                    switch row {
                                    case .header(let title, _): header(title)
                                    case .item(let item):
                                        CheatSheetItemRow(item: item, scale: layout.scale) { onSelect(item) }
                                            .frame(height: layout.rowHeight)
                                    }
                                }
                            }
                            .frame(width: layout.columnWidth)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(layout.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HUDBackdrop(cornerRadius: 18, contrast: .high))
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12 * layout.scale, weight: .semibold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 6 * layout.scale)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: layout.rowHeight)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct CheatSheetItemRow: View {
    let item: CheatSheetItem
    let scale: CGFloat
    let action: () -> Void
    @State private var isHovered = false

    /// The microphone key is drawn as a symbol in the color of the text, the
    /// way the menu draws it.
    private var shortcut: Text {
        guard item.shortcut.last == CheatSheetSupport.microphoneKey else { return Text(item.shortcut) }
        return Text(item.shortcut.dropLast()) + Text(Image(systemName: "mic"))
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(item.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                shortcut
                    .fontWeight(.medium)
                    .fixedSize()
            }
            .font(.system(size: 12 * scale))
            .padding(.horizontal, 6 * scale)
            .frame(maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(isHovered ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help((item.submenus + [item.title]).joined(separator: " › "))
    }
}
