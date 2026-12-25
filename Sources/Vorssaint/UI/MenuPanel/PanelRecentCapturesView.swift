// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import AVFoundation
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
    @Environment(\.notchSettingsPreview) private var settingsPreview
    @State private var confirmingClear = false
    @State private var selection = RecentCaptureSelection()

    var onClose: (() -> Void)?
    /// Inside the island the list becomes a rail of cards that fill this
    /// area and continue sideways.
    var notchSize: CGSize? = nil

    private var text: RecentCaptureStrings {
        FeatureStrings.recentCaptures(l10n.language)
    }

    private var visibleEntries: [RecentCaptureEntry] { Self.visible(history.entries) }
    private var allowsSelection: Bool { notchSize != nil && !settingsPreview }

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
        .onChange(of: visibleEntries.contains { $0.kind == .screenshot }, initial: true) { _, hasImages in
            if hasImages && !settingsPreview { history.prepareForCopy() }
        }
        .onChange(of: visibleEntries.map(\.id)) { _, ids in selection.retain(ids) }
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
        let islandScreenshot = notchSize != nil && entry.kind == .screenshot
        let spacing: CGFloat = islandScreenshot ? 8 : 10
        return HStack(spacing: spacing) {
            preview(entry, width: islandScreenshot ? 92 : 104)
            VStack(alignment: .leading, spacing: islandScreenshot ? 3 : 5) {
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
                    .environment(\.locale, l10n.language.formattingLocale())
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    // A long recording age on the island can use the gap before the spacer.
                    .padding(.trailing, notchSize != nil && entry.kind == .recording ? -spacing : 0)
                HStack(spacing: 6) {
                    let title = entry.kind == .screenshot ? text.restore : text.open
                    Button {
                        open(entry)
                    } label: {
                        if islandScreenshot {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 10, weight: .semibold))
                        } else {
                            Text(title)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                    .help(title)
                    .accessibilityLabel(title)
                    if entry.kind == .screenshot {
                        let copy = FeatureStrings.screenshot(l10n.language).copyButton
                        Button {
                            history.copy(entry)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help(copy)
                        .accessibilityLabel(copy)
                        .disabled(history.copyChangeCount == nil)
                    }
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

    @ViewBuilder
    private func preview(_ entry: RecentCaptureEntry, width: CGFloat) -> some View {
        let thumbnail = history.thumbnail(for: entry)
        let selected = allowsSelection && selection.ids.contains(entry.id)
        let preview = ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.black.opacity(0.13))
            if let thumbnail {
                Image(nsImage: thumbnail)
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
        .frame(width: width, height: 68)
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1),
                              lineWidth: selected ? 2 : 1)
        }
        .overlay {
            CaptureFileDragSource(
                onClick: allowsSelection ? { click(entry, modifiers: $0) } : nil,
                payloads: { dragPayloads(from: entry) }
            )
            .accessibilityHidden(true)
        }
        if allowsSelection {
            preview
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.kind == .screenshot ? text.restore : text.open)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { open(entry) }
        } else {
            preview
        }
    }

    private func open(_ entry: RecentCaptureEntry) {
        selection = RecentCaptureSelection()
        history.open(entry)
    }

    private func click(_ entry: RecentCaptureEntry, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.shift) {
            selection.extend(to: entry.id, in: visibleEntries.map(\.id))
        } else if modifiers.contains(.command) {
            selection.toggle(entry.id)
        } else {
            open(entry)
        }
    }

    private func dragPayloads(from entry: RecentCaptureEntry) -> [CaptureFileDragSource.Payload] {
        let entries = allowsSelection ? selection.entriesToDrag(from: entry.id, in: visibleEntries) : [entry]
        var usedScreenshotNames: Set<String> = []
        let payloads = RecentCaptureDrag.payloads(for: entries) { capture -> CaptureFileDragSource.Payload? in
            guard let writer = history.dragWriter(for: capture, usedScreenshotNames: &usedScreenshotNames) else {
                return nil
            }
            return CaptureFileDragSource.Payload(writer: writer, thumbnail: history.thumbnail(for: capture))
        }
        if payloads.isEmpty {
            history.reload()
            QuickToolHUD.show(icon: "exclamationmark.triangle", message: text.dragFailed)
        }
        return payloads
    }
}

/// Thumbnail clicks and native file drags use the same mouse surface.
private struct CaptureFileDragSource: NSViewRepresentable {
    struct Payload {
        let writer: NSPasteboardWriting
        let thumbnail: NSImage?
    }

    let onClick: ((NSEvent.ModifierFlags) -> Void)?
    let payloads: () -> [Payload]

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.onClick = onClick
        view.payloads = payloads
    }

    final class DragView: NSView, NSDraggingSource {
        var onClick: ((NSEvent.ModifierFlags) -> Void)?
        var payloads: (() -> [Payload])?
        private var press: (location: NSPoint, modifiers: NSEvent.ModifierFlags)?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            press = (event.locationInWindow, event.modifierFlags)
        }

        override func mouseUp(with event: NSEvent) {
            guard let press else { return }
            self.press = nil
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            onClick?(press.modifiers)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start = press?.location else { return }
            let point = event.locationInWindow
            guard hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
            press = nil
            guard let payloads = payloads?(), !payloads.isEmpty else { return }
            let items = payloads.enumerated().map { index, payload in
                let item = NSDraggingItem(pasteboardWriter: payload.writer)
                let image = payload.thumbnail ?? (payload.writer as? URL).map { NSWorkspace.shared.icon(forFile: $0.path) }
                    ?? NSWorkspace.shared.icon(for: .png)
                let rect = AVMakeRect(aspectRatio: image.size, insideRect: bounds)
                let offset = CGFloat(min(index, 3)) * 3
                item.setDraggingFrame(rect.offsetBy(dx: offset, dy: -offset), contents: image)
                return item
            }
            beginDraggingSession(with: items, event: event, source: self)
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
