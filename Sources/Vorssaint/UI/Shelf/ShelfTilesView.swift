// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// A transparent strip that moves the whole panel when dragged. Used over the
/// header and empty shelf space; tiles stay free to start item drags.
struct WindowMoveHandle: NSViewRepresentable {
    var acceptsDrops = false

    func makeNSView(context: Context) -> ShelfPanelMoveView {
        let view = ShelfPanelMoveView()
        view.acceptsDrops = acceptsDrops
        return view
    }

    func updateNSView(_ nsView: ShelfPanelMoveView, context: Context) {
        nsView.acceptsDrops = acceptsDrops
    }
}

class ShelfPanelMoveView: NSView {
    var acceptsDrops = false {
        didSet { syncDraggedTypes() }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        syncDraggedTypes()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        ShelfService.shared.beginInteraction()
        defer { ShelfService.shared.endInteraction() }
        window?.performDrag(with: event)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = dropOperation(for: sender)
        ShelfService.shared.setDropTargeted(operation != [])
        return operation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = dropOperation(for: sender)
        ShelfService.shared.setDropTargeted(operation != [])
        return operation
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        ShelfService.shared.setDropTargeted(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let accepted = acceptsDrops && ShelfService.shared.accept(draggingInfo: sender)
        ShelfService.shared.setDropTargeted(false)
        return accepted
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        ShelfService.shared.setDropTargeted(false)
    }

    private func syncDraggedTypes() {
        unregisterDraggedTypes()
        if acceptsDrops {
            registerForDraggedTypes(ShelfService.tileDropTypes)
        }
    }

    private func dropOperation(for sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptsDrops,
              !ShelfService.shared.isInternalDragActive,
              ShelfService.shared.canAcceptPasteboard(sender.draggingPasteboard) else {
            return []
        }
        return .copy
    }
}

/// The shelf's item tiles, in AppKit so they can do what SwiftUI's `.onDrag`
/// can't: drag several selected items out at once, and remove them from the
/// shelf once the drop is accepted somewhere.
struct ShelfTilesView: NSViewRepresentable {
    var items: [ShelfService.Item]
    /// Only here to make this view compare unequal after an in-place item
    /// swap; see ShelfService.contentRevision. Never read.
    var contentRevision: Int
    var selection: Set<UUID>
    var expandedBatches: Set<UUID>
    var pinnedIDs: Set<UUID>
    var revealID: UUID?
    var revealSerial: Int
    /// The island lays tiles out sideways: rows fill its height and columns
    /// continue past its edge, so a short strip never scrolls down.
    var sideways = false
    var dragToReorder = false
    /// Without a Quick Look callback, double-click opens the file externally.
    var filePreviewCallback: ((UUID, URL) -> Void)?

    static let tileSize = NSSize(width: 78, height: 88)
    static let spacing: CGFloat = 10
    static let inset: CGFloat = 4

    func makeNSView(context: Context) -> NSScrollView {
        // A view built now has nothing to reveal: the docked shelf rebuilds
        // one whenever a drag comes near, and it must open where it left off.
        context.coordinator.revealedSerial = revealSerial
        let scroll = ResizingScrollView()
        // SwiftUI lays the strip out before it has a size, so the sideways
        // strip lays out again on resize, keeping its tiles while one is dragged.
        let coordinator = context.coordinator
        scroll.sizeChanged = { [weak scroll, sideways] in
            guard sideways, let scroll, let items = coordinator.lastRebuiltItems,
                  !ShelfService.shared.isInternalDragActive else { return }
            Self.rebuildTiles(scroll: scroll, items: items,
                              selection: coordinator.lastRebuiltSelection ?? [],
                              expandedBatches: coordinator.lastRebuiltExpandedBatches ?? [],
                              pinnedIDs: coordinator.lastRebuiltPinnedIDs ?? [],
                              coordinator: coordinator)
        }
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.hasVerticalScroller = false
        scroll.scrollerStyle = .overlay
        scroll.horizontalScrollElasticity = sideways ? .allowed : .none
        scroll.verticalScrollElasticity = sideways ? .none : .allowed
        scroll.contentView.drawsBackground = false
        let document = FlippedView()
        // The island's own surface takes drops there, so a media drop can
        // still offer optimizing instead of landing straight on the shelf.
        document.acceptsDrops = !sideways
        document.sideways = sideways
        document.wantsLayer = true
        scroll.documentView = document
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        if let document = scroll.documentView as? FlippedView {
            document.dragToReorder = dragToReorder
            document.filePreviewCallback = filePreviewCallback
        }
        Self.rebuildTiles(scroll: scroll, items: items, selection: selection, expandedBatches: expandedBatches,
                          pinnedIDs: pinnedIDs, revealID: revealID, revealSerial: revealSerial, coordinator: context.coordinator)
    }

    /// Updates the tile layout. Shared with `ShelfTileView`, which
    /// calls this directly (bypassing SwiftUI) right after a successful
    /// merge onto a tile, whether the drag came from outside the app or from
    /// another tile: SwiftUI's own `updateNSView` observably lags behind the
    /// mutation while an AppKit drag session is still unwinding, so the
    /// merged tile otherwise stays visually stale until some later,
    /// unrelated event forces a redraw.
    ///
    /// Skips the layout pass entirely when nothing has actually
    /// changed since the last call for this view: SwiftUI calls updateNSView
    /// on every re-render of the enclosing view, not only when this view's
    /// own inputs change.
    static func rebuildTiles(scroll: NSScrollView,
                             items: [ShelfService.Item],
                             selection: Set<UUID>,
                             expandedBatches: Set<UUID>,
                             pinnedIDs: Set<UUID>,
                             revealID: UUID? = nil,
                             revealSerial: Int = 0,
                             coordinator: Coordinator? = nil) {
        guard let document = scroll.documentView else { return }

        let tile = Self.tileSize
        let inset = Self.inset
        let spacing = Self.spacing
        // The document remembers its flow, so a rebuild started by a tile
        // after a merge lays out the same way SwiftUI did.
        let sideways = (document as? FlippedView)?.sideways == true
        let contentWidth = max(scroll.contentSize.width, 276)
        let columns = ShelfTileLayout.columnCount(contentWidth: contentWidth,
                                                   tileWidth: tile.width,
                                                   spacing: spacing,
                                                   inset: inset)
        let rows = sideways
            ? ShelfTileLayout.rowCount(contentHeight: scroll.contentSize.height, tileHeight: tile.height,
                                       spacing: spacing, inset: inset)
            : max(1, Int(ceil(Double(items.count) / Double(columns))))
        let frame: (Int) -> CGRect = { index in
            sideways
                ? ShelfTileLayout.sidewaysTileFrame(index: index, rows: rows, tileSize: tile, spacing: spacing, inset: inset)
                : ShelfTileLayout.tileFrame(index: index, columns: columns, tileSize: tile, spacing: spacing, inset: inset)
        }

        // Item.== is id-only (by design, for selection/lookup purposes
        // elsewhere), which isn't the question this cache needs answered:
        // ShelfService.replaceItem swaps in a same-id item with a healed
        // URL/title/icon after a moved or renamed file's bookmark
        // resolves, and an id-only comparison would call that "unchanged"
        // and leave the tile showing the stale pre-heal name indefinitely.
        let unchanged = coordinator.map {
            items.count == $0.lastRebuiltItems?.count
                && zip(items, $0.lastRebuiltItems ?? []).allSatisfy { $0.hasSameContent(as: $1) }
                && selection == $0.lastRebuiltSelection
                && expandedBatches == $0.lastRebuiltExpandedBatches
                && pinnedIDs == $0.lastRebuiltPinnedIDs
                && scroll.contentSize == $0.lastRebuiltContentSize
        } ?? false
        if unchanged {
            // Revealing does not require rebuilding any tile, so keep the
            // add-serial check independent from the redraw cache.
            if let coordinator {
                revealIfNeeded(in: document, frame: frame, items: items,
                               revealID: revealID, revealSerial: revealSerial, coordinator: coordinator)
            }
            return
        }
        // Changing the selection retires the old gesture even if it still resolves
        // to the same files (for example, when dragging an unselected tile).
        let sameSelection = (coordinator?.lastRebuiltSelection ?? selection) == selection
        coordinator?.lastRebuiltItems = items
        coordinator?.lastRebuiltSelection = selection
        coordinator?.lastRebuiltExpandedBatches = expandedBatches
        coordinator?.lastRebuiltPinnedIDs = pinnedIDs
        coordinator?.lastRebuiltContentSize = scroll.contentSize

        // AppKit sends the rest of a mouse gesture to the original view.
        // Keep it attached through thumbnail updates, including a pile's new face.
        let existing = document.subviews
        for (index, item) in items.enumerated() {
            let selected = selection.contains(item.id)
            let expanded = expandedBatches.contains(item.id)
            let pinned = pinnedIDs.contains(item.id)
            let old = index < existing.count ? existing[index] : nil
            let view: ShelfTileView
            if sameSelection, let tile = old as? ShelfTileView,
               tile.updateContent(item, isSelected: selected, isExpanded: expanded, isPinned: pinned) {
                view = tile
            } else {
                view = ShelfTileView(item: item, isSelected: selected, isExpanded: expanded, isPinned: pinned)
                if let old {
                    document.replaceSubview(old, with: view)
                } else {
                    document.addSubview(view)
                }
            }
            view.frame = frame(index)
        }
        existing.dropFirst(items.count).forEach { $0.removeFromSuperview() }
        if sideways {
            let size = ShelfTileLayout.sidewaysDocumentSize(itemCount: items.count, rows: rows,
                                                             visibleSize: scroll.contentSize, tileSize: tile,
                                                             spacing: spacing, inset: inset)
            scroll.hasHorizontalScroller = size.width > scroll.contentSize.width + 1
            document.frame = NSRect(origin: .zero, size: size)
        } else {
            let contentHeight = inset * 2 + CGFloat(rows) * tile.height + CGFloat(max(0, rows - 1)) * spacing
            scroll.hasVerticalScroller = contentHeight > scroll.contentSize.height + 1
            document.frame = NSRect(x: 0,
                                    y: 0,
                                    width: contentWidth,
                                    height: max(contentHeight, scroll.contentSize.height))
        }
        if let coordinator {
            revealIfNeeded(in: document, frame: frame, items: items,
                           revealID: revealID, revealSerial: revealSerial, coordinator: coordinator)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Remembers which add has been honored, so the shelf scrolls once per
    /// arrival and stays put for every other redraw. Keyed on the add serial
    /// rather than the resolved target: the target alone changes when a pile
    /// is expanded or collapsed with nothing added, and repeats when two
    /// files land in the same collapsed pile back to back.
    final class Coordinator {
        var revealedSerial: Int?
        var lastRebuiltItems: [ShelfService.Item]?
        var lastRebuiltSelection: Set<UUID>?
        var lastRebuiltExpandedBatches: Set<UUID>?
        var lastRebuiltPinnedIDs: Set<UUID>?
        var lastRebuiltContentSize: NSSize?
    }

    /// Brings a newly added tile into view. scrollToVisible already does
    /// nothing when the rect is on screen, so a shelf with room to spare
    /// never moves.
    private static func revealIfNeeded(in document: NSView,
                                       frame: (Int) -> CGRect,
                                       items: [ShelfService.Item],
                                       revealID: UUID?,
                                       revealSerial: Int,
                                       coordinator: Coordinator) {
        guard let revealID,
              ShelfRevealSupport.shouldReveal(serial: revealSerial, lastHonored: coordinator.revealedSerial)
        else { return }
        guard let index = items.firstIndex(where: { $0.id == revealID }) else { return }
        // Ordered after the index lookup so each guard reads as its own
        // precondition, rather than recording the serial ahead of a check
        // that still has to pass.
        coordinator.revealedSerial = revealSerial
        let target = frame(index)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.allowsImplicitAnimation = true
            document.scrollToVisible(target)
        }
        // The animated bounds change above doesn't post the notification the
        // scroller listens for, so nudge it directly or its knob lags behind.
        if let scrollView = document.enclosingScrollView {
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    private final class ResizingScrollView: NSScrollView {
        var sizeChanged: (() -> Void)?

        override func setFrameSize(_ newSize: NSSize) {
            let oldSize = frame.size
            super.setFrameSize(newSize)
            if newSize != oldSize { sizeChanged?() }
        }
    }

    fileprivate final class FlippedView: ShelfPanelMoveView {
        var sideways = false
        var dragToReorder = false
        var filePreviewCallback: ((UUID, URL) -> Void)?
        override var isFlipped: Bool { true }

        private(set) var previewTarget: (id: UUID, placement: ShelfTileDropPlacement)?
        private let gaps = CAShapeLayer()
        private var pendingExit: DispatchWorkItem?

        override func willRemoveSubview(_ subview: NSView) {
            resetPreview()
            super.willRemoveSubview(subview)
        }

        // Crossing the spacing between tiles should not briefly close the gap.
        func leaveSlot(_ id: UUID) {
            guard previewTarget?.id == id else { return }
            pendingExit?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.resetPreview(animated: true)
            }
            pendingExit = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: work)
        }

        // Animate the presentation layers only. AppKit must keep hit-testing
        // the original grid, even as another tile slides beneath the pointer.
        func preview(_ id: UUID, placement: ShelfTileDropPlacement) {
            pendingExit?.cancel()
            pendingExit = nil
            guard dragToReorder, previewTarget?.id != id || previewTarget?.placement != placement else { return }
            let tiles = subviews.compactMap { $0 as? ShelfTileView }
            guard let slots = ShelfService.shared.previewSlots(relativeTo: id, placement: placement),
                  slots.count <= tiles.count else { resetPreview(); return }
            previewTarget = (id, placement)
            let holes = CGMutablePath()
            var destinations: [UUID: CGRect] = [:]
            for (slot, tile) in zip(slots, tiles) {
                if let slot {
                    destinations[slot] = tile.frame
                } else {
                    holes.addRoundedRect(in: tile.frame.insetBy(dx: 1, dy: 1), cornerWidth: 10, cornerHeight: 10)
                }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            gaps.frame = bounds
            gaps.fillColor = NSColor.white.withAlphaComponent(0.06).cgColor
            gaps.strokeColor = NSColor.white.withAlphaComponent(0.28).cgColor
            gaps.path = holes
            if gaps.superlayer == nil { layer?.insertSublayer(gaps, at: 0) }
            CATransaction.commit()
            for tile in tiles { tile.previewFrame(destinations[tile.itemID]) }
        }

        func resetPreview(animated: Bool = false) {
            guard previewTarget != nil else { return }
            pendingExit?.cancel()
            pendingExit = nil
            previewTarget = nil
            gaps.removeFromSuperlayer()
            for case let tile as ShelfTileView in subviews {
                tile.previewFrame(tile.frame, animated: animated)
            }
        }

        // Register the empty strip only for a child drag. At all other
        // times the island's own surface handles incoming files.
        private func endTarget(_ sender: NSDraggingInfo) -> UUID? {
            guard dragToReorder, let last = subviews.last, ShelfService.shared.canExtractDrag else { return nil }
            let point = convert(sender.draggingLocation, from: nil)
            let afterLast = sideways
                ? point.x > last.frame.maxX || (point.x >= last.frame.minX && point.y > last.frame.maxY)
                : point.y > last.frame.maxY || (point.y >= last.frame.minY && point.x > last.frame.maxX)
            guard afterLast else { return nil }
            return ShelfService.shared.items.last?.id
        }

        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
            if let id = endTarget(sender) {
                preview(id, placement: .after)
                return .move
            }
            if let id = previewTarget?.id { leaveSlot(id) }
            return sideways ? [] : super.draggingUpdated(sender)
        }

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            draggingUpdated(sender)
        }

        override func draggingExited(_ sender: NSDraggingInfo?) {
            if !sideways { super.draggingExited(sender) }
            if let id = previewTarget?.id { leaveSlot(id) }
        }

        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            resetPreview()
            if let id = endTarget(sender) {
                return ShelfService.shared.reorderInternalDrag(relativeTo: id, placement: .after)
            }
            return !sideways && super.performDragOperation(sender)
        }

        // The island is a fixed window, so its empty tile space must not
        // drag it the way it drags the floating shelf.
        override func mouseDown(with event: NSEvent) {
            guard !sideways else { return }
            super.mouseDown(with: event)
        }
    }
}

extension ShelfTilesView {
    init(shelf: ShelfService, sideways: Bool = false, dragToReorder: Bool,
         filePreviewCallback: ((UUID, URL) -> Void)?) {
        self.init(items: shelf.visibleItems, contentRevision: shelf.contentRevision,
                  selection: shelf.selection, expandedBatches: shelf.expandedBatches,
                  pinnedIDs: shelf.pinnedIDs, revealID: shelf.revealTargetID, revealSerial: shelf.addSerial,
                  sideways: sideways, dragToReorder: dragToReorder, filePreviewCallback: filePreviewCallback)
    }
}

/// One tile. Click toggles selection; dragging starts a drag of the whole
/// selection (or just this tile if it isn't selected); a successful drop
/// removes the dragged tiles from the shelf.
final class ShelfTileView: NSView, NSDraggingSource {
    private var item: ShelfService.Item
    fileprivate var itemID: UUID { item.id }
    private let isSelected: Bool
    private let isExpanded: Bool
    private let isPinned: Bool
    private var mouseDownPoint: NSPoint = .zero
    private var mouseDownModifiers: NSEvent.ModifierFlags = []
    private var pendingDragEvent: NSEvent?
    private var pendingDragID: UUID?
    private var dragPreparation: DispatchWorkItem?
    private var actionFiles: ShelfMenuFiles?
    private var handlingControlClick = false
    private var didDrag = false
    private var draggedIDs: [UUID] = []
    private var isDropTargeted = false
    private var pendingRebuildAfterDrag = false
    private let iconView = NSImageView()
    private var closeButton: NSButton!
    private var pinBadge: NSImageView?
    private var expandButton: NSButton?
    private let sharePresenter = ShelfSharePresenter()

    init(item: ShelfService.Item, isSelected: Bool, isExpanded: Bool, isPinned: Bool) {
        self.item = item
        self.isSelected = isSelected
        self.isExpanded = isExpanded
        self.isPinned = isPinned
        super.init(frame: NSRect(origin: .zero, size: ShelfTilesView.tileSize))
        wantsLayer = true
        layer?.cornerRadius = 10
        syncChrome()
        registerForDraggedTypes(ShelfService.tileDropTypes)
        buildSubviews()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    fileprivate func updateContent(_ item: ShelfService.Item, isSelected: Bool,
                                   isExpanded: Bool, isPinned: Bool) -> Bool {
        // A pending tooltip was composed for the old item. Retiring its
        // owner on a logical change also covers changes inside a pile.
        guard self.isSelected == isSelected, self.isExpanded == isExpanded, self.isPinned == isPinned,
              self.item.hasSameContent(as: item, ignoringThumbnails: true) else { return false }
        let iconChanged = self.item.icon !== item.icon || self.item.hasContentThumbnail != item.hasContentThumbnail
        self.item = item
        if iconChanged { updateIcon() }
        return true
    }

    private func updateIcon() {
        guard let well = iconView.superview else { return }
        // The fallback icon keeps its generic inset until a decoded frame arrives.
        let hasThumbnail = item.hasContentThumbnail
        iconView.frame = well.bounds.insetBy(dx: hasThumbnail ? 4 : 13, dy: hasThumbnail ? 4 : 8)
        iconView.image = item.icon
        // Even a read-only NSImageView registers file drops. AppKit routes
        // them independently of hitTest, interrupting the tile at its center.
        iconView.unregisterDraggedTypes()
    }

    private func syncChrome() {
        layer?.backgroundColor = isSelected
            ? NSColor.controlAccentColor.withAlphaComponent(0.09).cgColor
            : nil
        if isSelected || isDropTargeted {
            layer?.borderWidth = isDropTargeted ? 2 : 1
            layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(isDropTargeted ? 1 : 0.55).cgColor
        } else {
            layer?.borderWidth = 0
            layer?.borderColor = nil
        }
    }

    private func setDropTargeted(_ targeted: Bool) {
        guard isDropTargeted != targeted else { return }
        isDropTargeted = targeted
        syncChrome()
    }

    fileprivate func previewFrame(_ destination: CGRect?, animated: Bool = true) {
        guard let layer else { return }
        let key = "shelf.reorder"
        let previous = layer.presentation()?.transform ?? CATransform3DIdentity
        layer.removeAnimation(forKey: key)
        let returning = destination == frame
        let motion = animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if returning && (!motion || CATransform3DIsIdentity(previous)) { return }
        let animation = CABasicAnimation(keyPath: destination == nil ? "opacity" : "transform")
        if let destination {
            let offset = CATransform3DMakeTranslation(destination.minX - frame.minX, destination.minY - frame.minY, 0)
            animation.fromValue = NSValue(caTransform3D: previous)
            animation.toValue = NSValue(caTransform3D: offset)
        } else {
            animation.fromValue = 0
            animation.toValue = 0
        }
        animation.duration = motion ? 0.18 : 0
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        animation.isRemovedOnCompletion = returning
        animation.fillMode = .forwards
        layer.add(animation, forKey: key)
    }

    private func buildSubviews() {
        if item.isBatch { addStackBackplates() }

        let iconWell = NSView(frame: NSRect(x: 7, y: 6, width: 64, height: 50))
        iconWell.wantsLayer = true
        iconWell.layer?.cornerRadius = 8
        iconWell.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.06).cgColor
        addSubview(iconWell)

        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.autoresizingMask = [.width, .height]
        iconWell.addSubview(iconView)
        updateIcon()

        if item.isBatch {
            let badge = NSTextField(labelWithString: "\(item.leafCount)")
            badge.frame = NSRect(x: 50, y: 39, width: 22, height: 15)
            badge.font = .systemFont(ofSize: 9, weight: .bold)
            badge.alignment = .center
            badge.textColor = .white
            badge.wantsLayer = true
            badge.layer?.cornerRadius = 7.5
            badge.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            addSubview(badge)

            let expand = NSButton(frame: NSRect(x: 4, y: 4, width: 17, height: 17))
            expand.image = NSImage(systemSymbolName: isExpanded ? "chevron.down.circle.fill" : "chevron.right.circle.fill",
                                   accessibilityDescription: nil)
            expand.isBordered = false
            expand.bezelStyle = .regularSquare
            expand.imagePosition = .imageOnly
            expand.contentTintColor = .secondaryLabelColor
            expand.target = self
            expand.action = #selector(toggleBatchExpansion)
            expandButton = expand
            addSubview(expand)
        }

        let label = NSTextField(labelWithString: item.title)
        label.frame = NSRect(x: 3, y: 59, width: 72, height: 24)
        label.font = .systemFont(ofSize: 10)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumNumberOfLines = 2
        label.textColor = .secondaryLabelColor
        addSubview(label)

        if isSelected {
            let badgeY: CGFloat = item.isBatch ? 22 : 4
            let badge = NSImageView(frame: NSRect(x: 4, y: badgeY, width: 16, height: 16))
            badge.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
            badge.unregisterDraggedTypes()
            badge.contentTintColor = .controlAccentColor
            addSubview(badge)
        }

        // Shares the corner with the remove button, which takes over on hover.
        if isPinned {
            let badge = NSImageView(frame: NSRect(x: 58, y: 4, width: 17, height: 17))
            badge.image = NSImage(systemSymbolName: "pin.circle.fill", accessibilityDescription: nil)
            badge.unregisterDraggedTypes()
            badge.contentTintColor = .controlAccentColor
            pinBadge = badge
            addSubview(badge)
        }

        closeButton = NSButton(frame: NSRect(x: 58, y: 4, width: 17, height: 17))
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)
        closeButton.isBordered = false
        closeButton.bezelStyle = .regularSquare
        closeButton.imagePosition = .imageOnly
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(removeSelf)
        closeButton.isHidden = true
        addSubview(closeButton)
    }

    private static func tooltipText(for item: ShelfService.Item) -> String {
        switch item.payload {
        case let .file(url):
            return ShelfTooltipSupport.text(forFileNamed: item.title, resolvedKind: resolvedFileKind(for: url))
        case let .text(string):
            return ShelfTooltipSupport.text(forText: string)
        case let .link(url):
            return ShelfTooltipSupport.text(forLink: url)
        case .batch:
            let breakdown = ShelfTooltipSupport.breakdown(of: item.tooltipLeafKinds)
            let s = L10n.shared.s
            let strings = ShelfTooltipStrings(itemsFormat: s.shelfTooltipItemsFormat,
                                              itemsFew: s.shelfTooltipItemsFew,
                                              imageSingular: s.shelfTooltipImageSingular,
                                              imageFew: s.shelfTooltipImageFew,
                                              imagePlural: s.shelfTooltipImagePlural,
                                              fileSingular: s.shelfTooltipFileSingular,
                                              fileFew: s.shelfTooltipFileFew,
                                              filePlural: s.shelfTooltipFilePlural,
                                              noteSingular: s.shelfTooltipNoteSingular,
                                              noteFew: s.shelfTooltipNoteFew,
                                              notePlural: s.shelfTooltipNotePlural,
                                              linkSingular: s.shelfTooltipLinkSingular,
                                              linkFew: s.shelfTooltipLinkFew,
                                              linkPlural: s.shelfTooltipLinkPlural,
                                              agreement: L10n.shared.language.countAgreement)
            return ShelfTooltipSupport.text(forPile: breakdown, strings: strings)
        }
    }

    /// The one part of this that has to touch the filesystem: the system's
    /// own localized description of what kind of file this is, the same
    /// text Finder's Get Info panel shows. A missing file or any other read
    /// failure is not worth surfacing here; the caller falls back to the
    /// name alone.
    private static func resolvedFileKind(for url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription
    }

    private func addStackBackplates() {
        for (index, offset) in [2, 1].enumerated() {
            let view = NSView(frame: NSRect(x: 7 + CGFloat(offset) * 3,
                                           y: 6 + CGFloat(offset) * 3,
                                           width: 64,
                                           height: 50))
            view.wantsLayer = true
            view.layer?.cornerRadius = 8
            view.layer?.backgroundColor = NSColor.white.withAlphaComponent(index == 0 ? 0.035 : 0.055).cgColor
            view.layer?.borderWidth = 1
            view.layer?.borderColor = NSColor.white.withAlphaComponent(0.05).cgColor
            addSubview(view)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.mouseEnteredAndExited, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        closeButton.isHidden = false
        pinBadge?.isHidden = true
        ShelfTooltipPopover.shared.scheduleShow(text: Self.tooltipText(for: item), for: self)
    }

    override func mouseExited(with event: NSEvent) {
        closeButton.isHidden = true
        pinBadge?.isHidden = false
        ShelfTooltipPopover.shared.hide()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // A window that is not key, like the reopened island, only passes the
    // first click to a view that accepts first mouse, which the thumbnail and
    // title do not. The buttons keep their own clicks.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is NSButton ? hit : self
    }

    override func rightMouseDown(with event: NSEvent) {
        presentContextMenu(with: event)
    }

    // AppKit would build the menu from this and block on the disk doing it.
    // The menu is resolved and popped up by presentContextMenu instead.
    override func menu(for event: NSEvent) -> NSMenu? { nil }

    /// The right-click menu acts on files the shelf resolves off the main
    /// thread, and its application rows need Launch Services and the disk. A
    /// click that arrives while either lookup runs is remembered and gets the
    /// menu of that resolution, so it never disappears and two menus can never
    /// race each other.
    private func presentContextMenu(with event: NSEvent) {
        ShelfService.shared.noteInteraction()
        // A tooltip already showing (or about to show, from a hover just
        // before the right-click) has no reason to stick around once a
        // context menu covers the same corner of the tile it anchors to.
        ShelfTooltipPopover.shared.hide()
        guard let origin = ShelfActionOrigin(self) else { return }
        ShelfService.shared.resolveTileMenu(startingAt: item, from: origin, event: event) { [weak self] files, apps, click in
            guard let self, self.actionFiles == nil else { return }
            self.actionFiles = files
            defer { self.actionFiles = nil }
            NSMenu.popUpContextMenu(self.makeMenu(files: files, applications: apps), with: click, for: self)
        }
    }

    private func makeMenu(files: ShelfMenuFiles, applications: [ShelfMenuApplication]) -> NSMenu {
        let strings = L10n.shared.s
        let menu = NSMenu()
        let pin = NSMenuItem(title: isPinned ? strings.shelfActionUnpin : strings.shelfActionPin,
                             action: #selector(togglePin),
                             keyEquivalent: "")
        pin.target = self
        pin.image = NSImage(systemSymbolName: isPinned ? "pin.slash" : "pin", accessibilityDescription: nil)
        menu.addItem(pin)
        if item.isBatch {
            let ungroup = NSMenuItem(title: FeatureStrings.notchFiles(L10n.shared.language).ungroup,
                                     action: #selector(ungroup), keyEquivalent: "")
            ungroup.target = self
            ungroup.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: nil)
            menu.addItem(ungroup)
        }
        // Notes and links have nothing to open or reveal.
        guard !files.urls.isEmpty else { return menu }
        menu.addItem(.separator())

        let open = NSMenuItem(title: strings.shelfActionOpen,
                              action: #selector(openFiles),
                              keyEquivalent: "")
        open.target = self
        menu.addItem(open)

        let openWith = NSMenuItem(title: strings.shelfActionOpenWith,
                                  action: nil,
                                  keyEquivalent: "")
        if applications.isEmpty {
            openWith.isEnabled = false
        } else {
            let submenu = NSMenu(title: strings.shelfActionOpenWith)
            for application in applications {
                let entry = NSMenuItem(title: application.name,
                                       action: #selector(openFilesWithApplication(_:)),
                                       keyEquivalent: "")
                entry.target = self
                entry.representedObject = application.url
                entry.image = application.icon
                submenu.addItem(entry)
            }
            openWith.submenu = submenu
        }
        menu.addItem(openWith)

        if AppFeature.screenshot.isAvailable, ShelfInteractionSupport.editableImage(in: files.urls) != nil {
            let edit = NSMenuItem(title: FeatureStrings.screenshot(L10n.shared.language).editButton,
                                  action: #selector(editImage),
                                  keyEquivalent: "")
            edit.target = self
            menu.addItem(edit)
        }

        menu.addItem(sharePresenter.shareMenuItem(for: files.currentReferences, title: strings.shelfActionShare))
        menu.addItem(.separator())

        let reveal = NSMenuItem(title: strings.cleanerRevealInFinder,
                                action: #selector(revealFiles),
                                keyEquivalent: "")
        reveal.target = self
        menu.addItem(reveal)
        return menu
    }

    override func mouseDown(with event: NSEvent) {
        cancelDragPreparation()
        mouseDownModifiers = event.modifierFlags
        if event.clickCount != 2 || event.modifierFlags.contains(.control) {
            ShelfService.shared.firstFileClick = nil
        }
        handlingControlClick = event.modifierFlags.contains(.control)
        if handlingControlClick {
            presentContextMenu(with: event)
            return
        }
        ShelfService.shared.noteInteraction()
        window?.makeKey()
        ShelfTooltipPopover.shared.hide()
        mouseDownPoint = event.locationInWindow
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !handlingControlClick else { return }
        if pendingDragID != nil { pendingDragEvent = event }
        guard !didDrag else { return }
        let point = event.locationInWindow
        if hypot(point.x - mouseDownPoint.x, point.y - mouseDownPoint.y) > 4 {
            didDrag = true
            beginItemDrag(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if handlingControlClick {
            handlingControlClick = false
            return
        }
        cancelDragPreparation()
        let shelf = ShelfService.shared
        let first = shelf.firstFileClick
        shelf.firstFileClick = nil
        guard !didDrag else { return }
        let modifiers = mouseDownModifiers.union(event.modifierFlags)
        switch ShelfInteractionSupport.tileClickAction(
            clickCount: event.clickCount,
            isBatch: item.isBatch,
            holdsFile: item.holdsFile,
            modifiers: modifiers
        ) {
        case .openFile:
            guard let first, first.file == item.fileCandidate,
                  let origin = ShelfActionOrigin(self), origin.sharesPresentation(with: first.origin) else { return }
            shelf.resolveFileForOpening(first.file, from: origin) { [weak self] reference in
                guard let self else { return }
                if item.supportsQuickLook,
                   let callback = (superview as? ShelfTilesView.FlippedView)?.filePreviewCallback {
                    callback(item.id, reference.filePathURL ?? first.file.url)
                    return
                }
                // Use ShelfWorkspaceOpening's Objective-C signature to pass
                // the verified NSURL itself, even on systems that bridge it to a path.
                let workspace: AnyObject = NSWorkspace.shared
                workspace.openURL?(reference, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
            }
        case .toggleBatchExpansion:
            shelf.toggleBatchExpansion(item.id)
        case .extendSelection:
            shelf.extendSelection(to: item.id)
        case .toggleSelection:
            if event.clickCount == 1, modifiers.isDisjoint(with: ShelfInteractionSupport.fileClickModifiers),
               let file = item.fileCandidate, let origin = ShelfActionOrigin(self) {
                shelf.firstFileClick = (file, origin)
            }
            shelf.toggleSelection(item.id)
        case .ignore:
            break
        }
    }

    @objc private func removeSelf() {
        window?.makeKey()
        ShelfService.shared.removeFromFiles([item.id])
    }

    @objc private func ungroup() {
        ShelfService.shared.ungroup(item.id)
    }

    @objc private func togglePin() {
        ShelfService.shared.toggleItemPin(item.id)
    }

    @objc private func toggleBatchExpansion() {
        ShelfService.shared.toggleBatchExpansion(item.id)
    }

    @objc private func openFiles() {
        actionFiles?.open(using: NSWorkspace.shared)
    }

    @objc private func openFilesWithApplication(_ sender: NSMenuItem) {
        guard let applicationURL = sender.representedObject as? URL else { return }
        actionFiles?.open(using: NSWorkspace.shared, with: applicationURL)
    }

    @objc private func editImage() {
        guard let files = actionFiles, ShelfInteractionSupport.editableImage(in: files.urls) != nil,
              let reference = files.currentReferences.first else { return }
        ScreenshotService.shared.editImage(at: reference)
    }

    @objc private func revealFiles() {
        actionFiles?.reveal(using: NSWorkspace.shared)
    }

    private func cancelDragPreparation() {
        dragPreparation?.cancel()
        dragPreparation = nil
        pendingDragID = nil
        pendingDragEvent = nil
    }

    private func beginItemDrag(with event: NSEvent) {
        let shelf = ShelfService.shared
        guard let source = window else { return }
        let dragged = shelf.dragItemsForTile(item.id)
        guard !dragged.isEmpty else { return }
        let selection = shelf.selection
        let id = UUID()
        pendingDragID = id
        pendingDragEvent = event
        dragPreparation = shelf.prepareDrag(dragged) { [weak self, weak source] prepared in
            guard let self, self.pendingDragID == id, let event = self.pendingDragEvent else { return }
            self.pendingDragID = nil
            self.pendingDragEvent = nil
            self.dragPreparation = nil
            guard let source, ShelfTilePresentation.isStillOnScreen(view: self, in: source),
                  NSEvent.pressedMouseButtons & 1 != 0, shelf.selection == selection else { return }
            let leaves = shelf.dragItemsForTile(self.item.id)
            guard leaves.count == dragged.count,
                  zip(leaves, dragged).allSatisfy({ $0.id == $1.id && $0.payload == $1.payload })
            else { return }

            shelf.finishPreparingDrag(prepared)
            guard !prepared.living.isEmpty else { return }
            self.draggedIDs = prepared.living.map(\.id)
            let draggingItems = prepared.living.map { entry in
                let draggingItem = NSDraggingItem(pasteboardWriter: shelf.pasteboardWriter(for: entry))
                draggingItem.setDraggingFrame(self.bounds, contents: entry.icon)
                return draggingItem
            }
            shelf.beginInternalDrag(items: prepared.living, from: source,
                                    containsPackageContent: prepared.containsPackageContent)
            shelf.beginInteraction()
            self.beginDraggingSession(with: draggingItems, event: event, source: self)
        }
    }

    private var strip: ShelfTilesView.FlippedView? { superview as? ShelfTilesView.FlippedView }
    private weak var extractionStrip: ShelfTilesView.FlippedView?

    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        guard !item.isBatch, let strip, strip.sideways, strip.dragToReorder,
              ShelfService.shared.canExtractDrag else { return }
        extractionStrip = strip
        strip.registerForDraggedTypes(ShelfService.tileDropTypes)
    }

    // MARK: NSDraggingSource

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        ShelfService.shared.sourceOperationMask(for: context)
    }

    func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
        ShelfService.shared.internalDragMoved(to: screenPoint)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        extractionStrip?.unregisterDraggedTypes()
        extractionStrip = nil
        strip?.resetPreview()
        // A non-empty operation means the drop was accepted somewhere — pull the
        // dragged tiles out of the shelf. A cancelled drag leaves them.
        DispatchQueue.main.async {
            ShelfService.shared.completeInternalDrag(dropAccepted: operation != [])
            ShelfService.shared.absorbOwnDrag()
        }
    }

    // MARK: NSDraggingDestination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let operation = draggingUpdated(sender)
        if operation != [], ShelfService.shared.edgePeekReveal == nil {
            ShelfService.shared.noteInteraction()
        }
        return operation
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let placement = dropPlacement(for: sender)
        setDropTargeted(placement == .merge)
        if let placement, placement != .merge {
            strip?.preview(item.id, placement: placement)
        } else {
            strip?.resetPreview(animated: true)
        }
        guard placement != nil else { return [] }
        return ShelfService.shared.isInternalDragActive ? .move : .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        setDropTargeted(false)
        strip?.leaveSlot(item.id)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropPlacement(for: sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let placement = dropPlacement(for: sender) else { return false }
        strip?.resetPreview()
        setDropTargeted(false)
        let shelf = ShelfService.shared
        pendingRebuildAfterDrag = placement == .merge
            ? shelf.merge(draggingInfo: sender, into: item.id)
            : shelf.reorderInternalDrag(relativeTo: item.id, placement: placement)
        return pendingRebuildAfterDrag
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        setDropTargeted(false)
        // Rebuilds here, not in performDragOperation: this is the last
        // callback AppKit makes on this tile for the drag, so it's safe
        // for the rebuild to remove it from the view hierarchy.
        guard pendingRebuildAfterDrag, let scroll = superview?.enclosingScrollView else { return }
        pendingRebuildAfterDrag = false
        ShelfTilesView.rebuildTiles(scroll: scroll,
                                   items: ShelfService.shared.visibleItems,
                                   selection: ShelfService.shared.selection,
                                   expandedBatches: ShelfService.shared.expandedBatches,
                                   pinnedIDs: ShelfService.shared.pinnedIDs)
    }

    private func dropPlacement(for sender: NSDraggingInfo) -> ShelfTileDropPlacement? {
        let shelf = ShelfService.shared
        guard let placement = shelf.tileDropPlacement(for: item.id, dragToReorder: strip?.dragToReorder == true) else { return nil }
        if placement == .merge {
            return shelf.canMergePasteboard(sender.draggingPasteboard, into: item.id) ? .merge : nil
        }
        // Only the entry edge has a threshold. Once open, the entire slot accepts the drop.
        if let strip, let source = sender.draggingSource as? ShelfTileView {
            guard !source.item.isBatch else { return nil }
            if source.superview === strip, strip.previewTarget?.id != item.id,
               !ShelfReorderSupport.reachedTarget(strip.convert(sender.draggingLocation, from: nil),
                                                  from: source.frame, to: frame) { return nil }
        }
        return placement
    }
}
