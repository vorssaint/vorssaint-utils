// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PanelRecentCapturesView: View {
    var onClose: () -> Void

    var body: some View {
        RecentCapturesView(onClose: onClose)
        .onAppear {
            PanelInteractionState.shared.viewKeepsPopoverOpen = true
        }
        .onDisappear { PanelInteractionState.shared.viewKeepsPopoverOpen = false }
    }
}

/// The same history surface is used by the menu panel and by the floating
/// palette opened from editors and the Command Bar.
struct RecentCapturesView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var history = RecentCaptureService.shared
    @Environment(\.notchPresentation) private var inNotch
    @State private var confirmingClear = false

    var onClose: (() -> Void)?
    /// Inside the island the list becomes a rail of cards that fill this
    /// area and continue sideways.
    var notchSize: CGSize? = nil

    private var text: RecentCaptureStrings {
        FeatureStrings.recentCaptures(l10n.language)
    }

    private var visibleEntries: [RecentCaptureEntry] { Self.visible(history.entries) }

    static func visible(_ entries: [RecentCaptureEntry]) -> [RecentCaptureEntry] {
        entries.filter { entry in
            entry.kind == .screenshot
                ? AppFeature.screenshot.isAvailable
                : AppFeature.screenRecorder.isAvailable
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if notchSize == nil { header }
            content
        }
        .onAppear { history.reload() }
        .confirmationDialog(text.clear,
                            isPresented: $confirmingClear,
                            titleVisibility: .visible) {
            Button(text.clear, role: .destructive) {
                history.clear()
            }
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(text.title, systemImage: "clock.arrow.circlepath")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Button {
                if inNotch { Self.confirmClearAboveIsland() } else { confirmingClear = true }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(text.clear)
            .accessibilityLabel(text.clear)
            .disabled(visibleEntries.isEmpty)
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(l10n.s.uninstallerCancel)
                .accessibilityLabel(l10n.s.uninstallerCancel)
            }
        }
    }

    /// The dialog would hang from the island as a sheet; there it asks on its own.
    static func confirmClearAboveIsland() {
        DispatchQueue.main.async {
            let l10n = L10n.shared
            let text = FeatureStrings.recentCaptures(l10n.language)
            guard NSAlert.confirmAboveIsland(text.clear, message: "", action: text.clear, destructive: true,
                                             cancel: l10n.s.uninstallerCancel) else { return }
            RecentCaptureService.shared.clear()
        }
    }

    @ViewBuilder
    private var content: some View {
        if visibleEntries.isEmpty {
            Text(text.empty)
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .frame(height: notchSize == nil ? 92 : nil)
                .frame(maxHeight: notchSize == nil ? nil : .infinity)
                .panelCard()
        } else if let notchSize {
            let rows = NotchLayout.railRows(count: visibleEntries.count,
                                            perRow: NotchLayout.railCapacity(width: notchSize.width, itemWidth: 236, spacing: 8),
                                            rowHeight: 88, spacing: 8, height: notchSize.height)
            let cardHeight = (notchSize.height - CGFloat(rows - 1) * 8) / CGFloat(rows)
            NotchRail(items: visibleEntries, rows: rows, itemWidth: 236, width: notchSize.width) { entry in
                row(entry).frame(height: cardHeight)
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    ForEach(visibleEntries) { entry in
                        row(entry)
                    }
                }
            }
            .frame(maxHeight: 300)
        }
    }

    private func row(_ entry: RecentCaptureEntry) -> some View {
        HStack(spacing: 10) {
            RecentCaptureThumbnailButton(title: openTitle(entry), symbolName: openSymbol(entry)) {
                history.open(entry)
            } content: {
                preview(entry)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.kind == .screenshot ? text.screenshot : text.recording)
                    .font(.system(size: 11.5, weight: .semibold))
                if entry.kind == .recording, let name = entry.recordingURL?.lastPathComponent {
                    Text(name)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(entry.createdAt, style: .relative)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                HStack(spacing: 6) {
                    openButton(entry)
                    Button {
                        history.copy(entry)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(text.copy)
                    .accessibilityLabel(text.copy)
                    Button {
                        history.remove(entry)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help(text.remove)
                    .accessibilityLabel(text.remove)
                }
            }
            Spacer(minLength: 0)
        }
        .panelCard()
    }

    /// An island card is too narrow for the label next to the copy and remove
    /// buttons, so there it becomes an icon with the label as its tooltip.
    @ViewBuilder
    private func openButton(_ entry: RecentCaptureEntry) -> some View {
        let title = openTitle(entry)
        if notchSize == nil {
            Button(title) { history.open(entry) }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
        } else {
            Button {
                history.open(entry)
            } label: {
                // Restoring reopens the capture in its full preview, so the
                // icon says "expand" rather than undo or back.
                Image(systemName: openSymbol(entry))
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
            .help(title)
            .accessibilityLabel(title)
        }
    }

    private func openTitle(_ entry: RecentCaptureEntry) -> String {
        entry.kind == .screenshot ? text.restore : text.open
    }

    private func openSymbol(_ entry: RecentCaptureEntry) -> String {
        entry.kind == .screenshot ? "arrow.up.left.and.arrow.down.right" : "arrow.up.forward.app"
    }

    @ViewBuilder
    private func preview(_ entry: RecentCaptureEntry) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.black.opacity(0.13))
            if let image = history.thumbnail(for: entry) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            } else {
                Image(systemName: entry.kind == .screenshot ? "photo" : (entry.audioOnly == true ? "waveform" : "film"))
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 104, height: 68)
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        )
    }
}

/// Clicking a thumbnail does what its Restore or Open button does: the
/// image is the most natural thing to click to get a capture back. A light
/// veil and the button's glyph show it is clickable while the pointer is over it.
///
/// The click is read by an AppKit view rather than a SwiftUI Button so the
/// same surface can also start a file drag: a second view layered over the
/// thumbnail to drag it out would take every mouse down and leave the click
/// dead. To drag captures out, pass `dragWriter` here instead of adding one.
private struct RecentCaptureThumbnailButton<Content: View>: View {
    let title: String
    let symbolName: String
    var dragImage: NSImage? = nil
    var dragWriter: (() -> NSPasteboardWriting?)? = nil
    let action: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var hovering = false

    var body: some View {
        content()
            .overlay {
                if hovering {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.black.opacity(0.35))
                        Image(systemName: symbolName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                RecentCaptureThumbnailSurface(title: title,
                                              dragImage: dragImage,
                                              dragWriter: dragWriter,
                                              onClick: action,
                                              onHover: { hovering = $0 })
            }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
    }
}

/// One mouse surface for the thumbnail: a press released without moving is
/// a click, a press moved past a few points starts a drag when a writer is
/// given. Hover and the tooltip live here too, since this view sits on top.
private struct RecentCaptureThumbnailSurface: NSViewRepresentable {
    let title: String
    let dragImage: NSImage?
    let dragWriter: (() -> NSPasteboardWriting?)?
    let onClick: () -> Void
    let onHover: (Bool) -> Void

    func makeNSView(context: Context) -> SurfaceView { SurfaceView() }

    func updateNSView(_ view: SurfaceView, context: Context) {
        view.toolTip = title
        view.dragImage = dragImage
        view.dragWriter = dragWriter
        view.onClick = onClick
        view.onHover = onHover
    }

    static func dismantleNSView(_ view: SurfaceView, coordinator: ()) {
        view.onHover?(false)
    }

    final class SurfaceView: NSView, NSDraggingSource {
        static let dragThreshold: CGFloat = 4

        var dragImage: NSImage?
        var dragWriter: (() -> NSPasteboardWriting?)?
        var onClick: (() -> Void)?
        var onHover: ((Bool) -> Void)?
        private var pressLocation: NSPoint?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero,
                                           options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                           owner: self))
        }

        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }

        override func mouseDown(with event: NSEvent) { pressLocation = event.locationInWindow }

        override func mouseUp(with event: NSEvent) {
            defer { pressLocation = nil }
            guard pressLocation != nil,
                  bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            onClick?()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start = pressLocation else { return }
            let point = event.locationInWindow
            guard hypot(point.x - start.x, point.y - start.y) >= Self.dragThreshold else { return }
            // Past the threshold the press is no longer a click, drag or not.
            pressLocation = nil
            guard let writer = dragWriter?() else { return }
            let item = NSDraggingItem(pasteboardWriter: writer)
            let image = dragImage ?? NSWorkspace.shared.icon(for: .png)
            item.setDraggingFrame(bounds, contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession,
                             sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            .copy
        }
    }
}

/// Borderless palette content. Its compact fixed width keeps the same list
/// readable over either editor without covering the work area.
struct RecentCapturesWindowView: View {
    var onClose: () -> Void

    var body: some View {
        RecentCapturesView(onClose: onClose)
            .padding(14)
            .frame(width: 440)
            .background(HUDBackdrop(cornerRadius: 18, contrast: .high))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
