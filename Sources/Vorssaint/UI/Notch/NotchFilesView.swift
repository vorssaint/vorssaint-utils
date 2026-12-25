// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import QuickLookUI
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
    @Environment(\.notchBand) private var band
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expandedActions = false
    @State private var showingActions = false
    @State private var outputPanel: NSSavePanel?
    @StateObject private var filePreview = ShelfFilePreview()
    @AppStorage(DefaultsKey.notchFilesDragToReorder) private var dragToReorder = false
    @AppStorage(DefaultsKey.notchFilesInlineImagePreview) private var quickLookEnabled = false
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
                               sideways: true, dragToReorder: dragToReorder,
                               filePreviewCallback: quickLookEnabled && !preview ? { id, url in
                                   filePreview.show(id: id, url: url, shelf: shelf, presenter: service.presentationWindow)
                               } : nil)
                    .frame(maxHeight: .infinity)
                    .background { if dragToReorder { reorderBackground } }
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
            } else if showsTiles, expandedActions, needsSplitActions {
                expandedTools
            } else if showsTiles {
                shelfHint
            }
        }, trailing: {
            if showsTiles {
                shelfActions
            } else if shelf.items.isEmpty, shelf.canUndoFilesEdit, !choosesDropDestination, presentedMediaSession == nil {
                undoButton
            }
        })
        .onChange(of: archives.mediaSession?.id) {
            service.refreshPresentation()
        }
        .onChange(of: archives.mediaPresented) { service.refreshPresentation() }
        .onChange(of: showingActions || outputPanel != nil || filePreview.itemID != nil) { _, active in
            if !preview { service.keepFileInteractionOpen(active) }
        }
        .onChange(of: shelf.contentRevision) {
            if let id = filePreview.itemID, !shelf.visibleItems.contains(where: { $0.id == id }) { filePreview.dismiss() }
        }
        .onChange(of: quickLookEnabled) { if !quickLookEnabled { filePreview.dismiss() } }
        .onDisappear {
            expandedActions = false
            filePreview.dismiss()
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

    // A physical camera can split the row. Keep both groups clear of it.
    private var needsSplitActions: Bool {
        band.besideCamera && band.side < 265
    }

    private var allSelected: Bool {
        !shelf.selection.isEmpty && shelf.visibleItems.allSatisfy { shelf.selection.contains($0.id) }
    }

    private var undoButton: some View {
        NotchIconButton(symbol: "arrow.uturn.backward", title: l10n.s.menuUndo + " (⌘Z)") {
            shelf.undoFilesEdit()
        }
        .disabled(!shelf.canUndoFilesEdit || archives.isRunning)
    }

    // A sheet dims the window's transparent margins. A native menu keeps the
    // explicit confirmation beside its trigger and uses the existing menu tracking.
    private var clearMenu: some View {
        Menu {
            Button(l10n.s.shelfClearAll, role: .destructive) {
                service.presentationWindow?.makeKey()
                shelf.removeFromFiles()
            }
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 28, height: 28)
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 28, height: 28)
        .disabled(archives.isRunning)
        .help(l10n.s.shelfClearAll)
        .accessibilityLabel(l10n.s.shelfClearAll)
    }

    private var expandedTools: some View {
        HStack(spacing: 1) {
            undoButton
            NotchIconButton(symbol: "arrow.up.arrow.down", title: text.dragToReorder, selected: dragToReorder) {
                dragToReorder.toggle()
            }
            NotchIconButton(symbol: allSelected ? "minus.circle" : "checkmark.circle",
                            title: allSelected ? FeatureStrings.clipboard(l10n.language).clearSelection : l10n.s.menuSelectAll) {
                if allSelected { shelf.clearSelection() } else { shelf.selectAllVisibleItems() }
            }
            NotchIconButton(symbol: quickLookEnabled ? "eye.fill" : "eye",
                            title: text.previewFiles + " · Quick Look", selected: quickLookEnabled) {
                quickLookEnabled.toggle()
            }
        }
        .transition(reduceMotion ? .opacity : .offset(x: 18).combined(with: .opacity))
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

    private var reorderBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return shape.fill(LinearGradient(colors: [Color.accentColor.opacity(0.14), Color.accentColor.opacity(0.04)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay {
                shape.strokeBorder(Color.accentColor.opacity(0.62), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [5, 5]))
            }
            .allowsHitTesting(false)
    }

    /// Two lines of quiet guidance, or how many tiles are selected.
    @ViewBuilder private var shelfHint: some View {
        let count = String(format: l10n.s.shelfSelectedFormat, shelf.selection.count)
        if dragToReorder {
            Label(shelf.selection.isEmpty ? text.dragToReorder : count,
                  systemImage: "arrow.up.arrow.down")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.accentColor).lineLimit(1)
                .help(text.dragToReorder)
        } else if shelf.selection.isEmpty {
            Text(l10n.s.shelfHint)
                .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                .help(l10n.s.shelfHint)
        } else {
            Text(count)
                .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var shelfActions: some View {
        HStack(spacing: 1) {
            if expandedActions && !needsSplitActions { expandedTools }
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
            NotchIconButton(symbol: expandedActions ? "chevron.right" : "ellipsis",
                            title: expandedActions ? l10n.s.shelfCollapse : text.moreActions) {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.24)) {
                    expandedActions.toggle()
                }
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
            // The shelf's trash takes the selection first, the whole
            // shelf only when nothing is selected.
            if shelf.selection.isEmpty {
                clearMenu
            } else {
                NotchIconButton(symbol: "trash.fill", title: l10n.s.shelfRemoveSelected) {
                    service.presentationWindow?.makeKey()
                    shelf.removeFromFiles(Array(shelf.selection))
                }
                .disabled(archives.isRunning)
            }
        }
        // Reserve the expanded width so the island's optional pin cannot
        // push Share and the disclosure control sideways mid-transition.
        .frame(minWidth: needsSplitActions ? 115 : 231, alignment: .trailing)
        .fixedSize()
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

/// Each Shelf presentation owns its Quick Look session. Keep the current
/// Space and foreground app when previewing from a nonactivating panel.
@MainActor
final class ShelfFilePreview: NSObject, ObservableObject, @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    @Published private(set) var itemID: UUID?
    private var urls: [URL] = []
    private weak var panel: QLPreviewPanel?
    private var resolution: ShelfFileResolution.Cancellation?

    func show(id: UUID, url: URL, shelf: ShelfService, presenter: NSPanel?) {
        guard let panel = QLPreviewPanel.shared() else { return }
        resolution?.cancel()
        itemID = id
        urls = [url]
        self.panel = panel
        panel.styleMask.insert(.nonactivatingPanel)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
        if let presenter { panel.level = NSWindow.Level(rawValue: presenter.level.rawValue + 1) }

        // Present the verified double-click immediately. Resolve the other
        // selected files off the main thread for arrow-key navigation.
        let selected = shelf.selection.union([id])
        guard selected.count > 1 else { return }
        let files = shelf.visibleItems.filter { selected.contains($0.id) && $0.supportsQuickLook }.compactMap(\.fileCandidate)
        guard files.count > 1 else { return }
        resolution = ShelfFileResolution.resolve(files.filter { $0.id != id }, on: .global(qos: .userInitiated)) { [weak self] result in
            guard !result.cancelled else { return }
            let entries = files.compactMap { file -> (UUID, URL)? in
                if file.id == id { return (id, url) }
                return file.openingURL(in: result)?.filePathURL.map { (file.id, $0) }
            }
            DispatchQueue.main.async {
                guard let self, self.itemID == id, let panel = self.panel, panel.isVisible,
                      panel.dataSource === self, let index = entries.firstIndex(where: { $0.0 == id }) else { return }
                self.urls = entries.map(\.1)
                panel.reloadData()
                panel.currentPreviewItemIndex = index
            }
        }
    }

    func windowWillClose(_ notification: Notification) { dismiss() }

    func dismiss() {
        resolution?.cancel()
        resolution = nil
        if let panel, panel.dataSource === self {
            panel.dataSource = nil
            panel.orderOut(nil)
        }
        if panel?.delegate === self { panel?.delegate = nil }
        panel = nil
        urls = []
        itemID = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        guard urls.indices.contains(index) else { return nil }
        return urls[index] as NSURL
    }
}
