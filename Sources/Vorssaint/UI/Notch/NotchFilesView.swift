// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct NotchFilesView: View {
    @ObservedObject var service: NotchService
    @ObservedObject private var shelf = ShelfService.shared
    @ObservedObject private var l10n = L10n.shared
    @State private var shareAnchor = ShelfSharePickerAnchor.Anchor()
    @ObservedObject private var features = FeatureRuntime.shared
    @ObservedObject private var archives = NotchFileToolsService.shared
    @ObservedObject private var media = NotchFileToolsService.shared.media
    @State private var actionInputs: [URL] = []
    @State private var supportedTools: [MediaTool] = []
    @State private var showingActions = false
    @State private var outputPanel: NSSavePanel?
    @State private var previewedImage: ShelfInlineImagePreview?
    @State private var previewImage: NSImage?
    @State private var previewDecodeCompleted = false
    @AppStorage(DefaultsKey.notchFilesInlineImagePreview) private var inlineImagePreviewEnabled = false
    @Environment(\.notchSettingsPreview) private var preview
    private var text: NotchFilesStrings { FeatureStrings.notchFiles(l10n.language) }

    /// Dragging media over the island asks where it goes.
    private var choosesDropDestination: Bool {
        service.choosingFileDropDestination && AppFeature.mediaTools.isAvailable
    }

    private var presentedMediaSession: NotchMediaSession? {
        archives.mediaPresented && AppFeature.mediaTools.isAvailable ? archives.mediaSession : nil
    }

    private var showsTiles: Bool {
        !choosesDropDestination && presentedMediaSession == nil && !shelf.items.isEmpty
    }

    /// An archive's outcome, below whatever the shelf shows.
    private var showsArchiveStatus: Bool {
        !service.choosingFileDropDestination && !archives.mediaPresented && AppFeature.mediaTools.isAvailable
    }

    var body: some View {
        VStack(spacing: NotchLayout.rowSpacing) {
            if choosesDropDestination {
                HStack(spacing: NotchFileToolsSupport.dropSpacing) {
                    dropDestination(FeatureStrings.notch(l10n.language).files, symbol: "tray.and.arrow.down",
                                    selected: !service.targetsMediaDrop)
                    dropDestination(text.optimizeMedia, symbol: "wand.and.stars", selected: service.targetsMediaDrop,
                                    available: archives.canAcceptMediaDrop)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let session = presentedMediaSession {
                MediaWorkspaceView(compact: true, onClose: archives.closeMedia,
                                   media: media, initialInputs: session.inputs,
                                   initialTool: session.tool, preservesServiceState: true,
                                   acceptsDirectDrops: false, workspace: archives.mediaSelection,
                                   onContentHeightChange: { mediaHeightChanged($0, id: session.id) },
                                   onToolChange: { service.refreshPresentation(transitionContent: .replace) })
                    .id(session.id)
            } else if let image = activeImagePreview {
                inlineImagePreview(image)
            } else if shelf.items.isEmpty {
                NotchEmptyView(symbol: "tray.and.arrow.down", message: FeatureStrings.notch(l10n.language).dropHint)
                    .frame(maxHeight: .infinity)
                    .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), style: StrokeStyle(lineWidth: 0.75, dash: [4, 5])) }
            } else {
                ShelfTilesView(items: shelf.visibleItems,
                               contentRevision: shelf.contentRevision,
                               selection: shelf.selection,
                               expandedBatches: shelf.expandedBatches,
                               pinnedIDs: shelf.pinnedIDs,
                               revealID: shelf.revealTargetID,
                               revealSerial: shelf.addSerial,
                               sideways: true,
                               imagePreviewCallback: inlineImagePreviewEnabled ? { id, url, title in
                                   previewedImage = ShelfInlineImagePreview(id: id, url: url, title: title)
                               } : nil)
                    .frame(maxHeight: .infinity)
            }
            if showsArchiveStatus {
                archiveStatus
                if archives.mediaSession != nil {
                    Button(action: archives.showMedia) {
                        Label(text.resumeMedia, systemImage: "wand.and.stars")
                    }.controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The shelf's hint and its actions sit in the island's top row, so the
        // tiles take the whole page; a running archive shows its progress there.
        .notchBand(leading: {
            if showsArchiveStatus, archives.isRunning {
                archiveProgress
            } else if showsTiles {
                shelfHint
            }
        }, trailing: {
            if showsTiles { shelfActions }
        })
        .onChange(of: archives.mediaSession?.id) {
            service.refreshPresentation()
        }
        .onChange(of: archives.mediaPresented) { service.refreshPresentation() }
        .onChange(of: showingActions || outputPanel != nil) { _, active in service.keepFileInteractionOpen(active) }
        .onChange(of: shelf.contentRevision) { _, _ in
            if let previewedImage, !shelf.visibleItems.contains(where: { $0.id == previewedImage.id }) {
                closeImagePreview()
            }
        }
        .onChange(of: inlineImagePreviewEnabled) { _, enabled in
            if !enabled { closeImagePreview() }
        }
        .onDisappear {
            closeImagePreview()
            outputPanel?.cancel(nil)
            outputPanel = nil
            // Only the island's own page holds the island open.
            if !preview { service.keepFileInteractionOpen(false) }
        }
        .onChange(of: features.revision) {
            if !AppFeature.mediaTools.isAvailable {
                archives.syncWithPreferences()
                showingActions = false
                outputPanel?.cancel(nil)
            }
        }
    }

    private var activeImagePreview: ShelfInlineImagePreview? {
        guard let previewedImage,
              shelf.visibleItems.contains(where: { $0.id == previewedImage.id }) else { return nil }
        return previewedImage
    }

    private func closeImagePreview() {
        previewedImage = nil
        previewImage = nil
        previewDecodeCompleted = false
    }

    private func inlineImagePreview(_ preview: ShelfInlineImagePreview) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
                Text(preview.title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Button(action: closeImagePreview) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(l10n.s.menuClose)
                .accessibilityLabel(l10n.s.menuClose)
            }
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.white.opacity(0.04))
                if let previewImage {
                    Image(nsImage: previewImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(8)
                } else if previewDecodeCompleted {
                    Image(systemName: "photo")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.tertiary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(.white.opacity(0.16), lineWidth: 0.75)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: preview.id) {
            previewImage = nil
            previewDecodeCompleted = false
            let decoded = await ImageThumbnailer.thumbnail(for: preview.url, pointSize: 640)
            guard !Task.isCancelled, previewedImage?.id == preview.id else { return }
            previewImage = decoded
            previewDecodeCompleted = true
        }
    }

    private func mediaHeightChanged(_ height: CGFloat, id: UUID) {
        let previous = archives.mediaContentHeight
        archives.updateMediaHeight(id: id, height: height)
        // Start the native resize in the same layout callback. Waiting for a
        // second SwiftUI update leaves the new controls inside the old frame,
        // and an unrelated preference refresh can settle it without animation.
        if archives.mediaContentHeight != previous { service.refreshPresentation() }
    }

    private func dropDestination(_ title: String, symbol: String, selected: Bool, available: Bool = true) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light))
            Text(title).font(.callout.weight(.medium)).multilineTextAlignment(.center)
            if !available { Text(l10n.s.mediaRunning).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(selected ? 0.14 : 0.04), in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.white.opacity(selected ? 0.7 : 0.2), lineWidth: selected ? 1.5 : 0.75)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .opacity(available ? 1 : 0.5)
    }

    // A sheet dims the window's transparent margins. A native menu keeps the
    // selection controls and destructive confirmation beside their trigger.
    private var shelfMenu: some View {
        Menu {
            Toggle(text.previewImagesInPlace, isOn: $inlineImagePreviewEnabled)
            Divider()
            Button(text.selectAll) { shelf.selectAllVisibleItems() }
            Button(text.deselectAll) { shelf.clearSelection() }
                .disabled(shelf.selection.isEmpty)
            Divider()
            Button(l10n.s.shelfClearAll, role: .destructive) { shelf.clear() }
                .disabled(archives.isRunning)
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 28, height: 28)
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(text.moreActions)
        .accessibilityLabel(text.moreActions)
    }

    private var fileActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { showingActions = false; chooseArchiveDestination() } label: {
                Label(text.archive, systemImage: "doc.zipper")
            }
            Text(text.archiveHint).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !supportedTools.isEmpty {
                Divider()
                ForEach(supportedTools) { tool in
                    Button {
                        showingActions = false
                        archives.openMedia(tool, inputs: actionInputs)
                    } label: { Text(toolTitle(tool)) }
                }
            }
        }
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Two lines of quiet guidance, or how many tiles are selected.
    @ViewBuilder private var shelfHint: some View {
        if shelf.selection.isEmpty {
            Text(l10n.s.shelfHint)
                .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                .help(l10n.s.shelfHint)
        } else {
            Text(String(format: l10n.s.shelfSelectedFormat, shelf.selection.count))
                .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var shelfActions: some View {
        HStack(spacing: 6) {
            if AppFeature.mediaTools.isAvailable {
                NotchIconButton(symbol: "wand.and.stars", title: l10n.s.mediaName) {
                    // Resolution touches the disk; ask the shelf for it off
                    // the main thread and ignore a second click meanwhile.
                    guard let origin = shareAnchor.origin else { return }
                    shelf.resolveActionFiles(.mediaTools, from: origin) { urls in
                        guard AppFeature.mediaTools.isAvailable, archives.canAcceptMediaDrop else { return }
                        actionInputs = urls
                        supportedTools = MediaTool.allCases.filter { $0.acceptsInputs(urls) }
                        showingActions = !urls.isEmpty
                    }
                }
                .disabled(!shelf.hasFilesForActions || !archives.canAcceptMediaDrop)
                .popover(isPresented: $showingActions) { fileActions.padding(14).frame(width: 270) }
            }
            NotchIconButton(symbol: "square.and.arrow.up", title: l10n.s.shelfActionShare) {
                guard let origin = shareAnchor.origin else { return }
                shelf.resolveActionFiles(.shareSheet, from: origin) { urls in
                    guard !urls.isEmpty else { return }
                    shareAnchor.present(urls)
                }
            }
            .background(ShelfSharePickerAnchor(anchor: shareAnchor))
            .disabled(!shelf.hasFilesForActions)
            // Removal stays one click away while the menu owns selection,
            // preview, and protected clear-all actions.
            if !shelf.selection.isEmpty {
                NotchIconButton(symbol: "trash.fill", title: l10n.s.shelfRemoveSelected) {
                    shelf.removeItems(Array(shelf.selection))
                }
                .disabled(archives.isRunning)
            }
            shelfMenu
        }
    }

    /// The count alone where the whole status would be cut beside the camera.
    private var archiveProgress: some View {
        let count = "\(archives.completed)/\(archives.total)"
        return HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            ViewThatFits(in: .horizontal) {
                Text("\(text.archive) · \(count)")
                Text(count)
            }
            .font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            NotchIconButton(symbol: "xmark", title: l10n.s.uninstallerCancel, action: archives.cancel)
                .disabled(archives.wasCancelled)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(text.archive) · \(count)")
    }

    /// How the last archive ended; its progress shows in the island's top row.
    @ViewBuilder private var archiveStatus: some View {
        if archives.isRunning {
            EmptyView()
        } else if let failure = archives.failure {
            Text(failure).font(.caption).foregroundStyle(.orange).lineLimit(3)
        } else if !archives.outputURLs.isEmpty {
            HStack {
                Label(text.saved, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Spacer()
                Button(l10n.s.mediaOpenInFinder) {
                    NSWorkspace.shared.activateFileViewerSelecting(archives.outputURLs)
                }
            }.font(.caption).controlSize(.small)
        } else if archives.wasCancelled {
            Text(l10n.s.mediaCancelled).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func toolTitle(_ tool: MediaTool) -> String {
        switch tool {
        case .videoCompressor: return l10n.s.mediaToolVideo
        case .gifMaker: return l10n.s.mediaToolGIF
        case .imageCompressor: return l10n.s.mediaToolImage
        case .textExtractor: return l10n.s.mediaToolText
        }
    }

    private func chooseArchiveDestination() {
        guard outputPanel == nil, !actionInputs.isEmpty, AppFeature.mediaTools.isAvailable else { return }
        let inputs = actionInputs
        let multiple = inputs.count > 1
        let panel: NSSavePanel
        if multiple {
            let folder = NSOpenPanel()
            folder.canChooseFiles = false
            folder.canChooseDirectories = true
            folder.allowsMultipleSelection = false
            panel = folder
        } else {
            panel = NSSavePanel()
            panel.allowedContentTypes = [.zip]
            panel.nameFieldStringValue = MediaSupport.uniqueOutputURL(
                in: inputs[0].deletingLastPathComponent(), baseName: inputs[0].lastPathComponent,
                fileExtension: "zip").lastPathComponent
        }
        panel.directoryURL = inputs[0].deletingLastPathComponent()
        panel.message = text.archiveHint
        outputPanel = panel
        let completed: (NSApplication.ModalResponse) -> Void = { response in
            outputPanel = nil
            guard response == .OK, let destination = panel.url,
                  AppFeature.mediaTools.isAvailable, AppFeature.shelf.isAvailable,
                  NotchSupport.isEnabled() else { return }
            archives.archive(inputs, destination: destination, directory: multiple)
            service.open(.files)
        }
        guard let island = service.presentationWindow, island.isVisible else {
            NSApp.activate(ignoringOtherApps: true)
            panel.begin(completionHandler: completed)
            return
        }
        // The island floats above ordinary windows, and a sheet would move and
        // reskin it. The panel opens on its own just above it instead, and the
        // pending outputPanel keeps the island open meanwhile.
        panel.level = NSWindow.Level(rawValue: island.level.rawValue + 1)
        // Like the island's other dialogs, it stays up while another app is active.
        panel.hidesOnDeactivate = false
        panel.begin { response in
            completed(response)
            // Dismissal restores the previous key window after this callback.
            DispatchQueue.main.async { if service.expanded { island.makeKey() } }
        }
        NSApp.activate(ignoringOtherApps: true)
        // Activation alone can leave the nonactivating island holding focus.
        panel.makeKeyAndOrderFront(nil)
    }
}

private struct ShelfInlineImagePreview: Equatable {
    let id: UUID
    let url: URL
    let title: String
}
