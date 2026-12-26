// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

private typealias ProductionMenuSupport = ShelfMenuSupport

/// Production drag completion runs with isolated windows and preferences.
enum ShelfDragCompletionContract {
    final class Window: NSWindow, ShelfPresentationWindow {
        var shelfPresentationID = UUID()
        var shown = true
        override var isVisible: Bool { shown }
        override func makeKey() {}
    }
    static func window() -> Window {
        Window(contentRect: CGRect(x: 0, y: 0, width: 276, height: 188),
               styleMask: .borderless, backing: .buffered, defer: true)
    }
    static let standaloneWindow = window()
    typealias ShelfService = Service
    typealias ShelfTileView = Tile
    struct NSEvent {
        static var pressedMouseButtons = 1
        var locationInWindow = NSPoint(x: 10, y: 10)
        let clickCount: Int
        var modifierFlags: AppKit.NSEvent.ModifierFlags
        init(clickCount: Int = 1, modifierFlags: AppKit.NSEvent.ModifierFlags = []) {
            self.clickCount = clickCount
            self.modifierFlags = modifierFlags
        }
    }
    enum ShelfMenuSupport {
        static var duringLookup: ((URL) -> Void)?

        static func prepare(for urls: [URL], on queue: DispatchQueue,
                            completion: @escaping ([ShelfMenuApplication]) -> Void) -> DispatchWorkItem {
            ProductionMenuSupport.prepare(for: urls, on: queue, applicationsFor: { url in
                precondition(!Thread.isMainThread)
                duringLookup?(url)
                return []
            }, completion: completion)
        }
    }

    final class NSWorkspace: NSObject {
        typealias OpenConfiguration = AppKit.NSWorkspace.OpenConfiguration
        static let shared = NSWorkspace()
        var openedURLs: [NSURL] = []
        var application: NSURL?
        var revealed: [NSURL] = []

        // The fixture can start at /var while filePathURL starts at /private/var.
        // Resolve only the parent so a different leaf cannot pass as the target.
        func openedFile(_ expected: URL) -> Bool {
            guard openedURLs.count == 1, let reference = openedURLs.first else {
                print("Shelf open count \(openedURLs.count), expected one")
                return false
            }
            let fresh = URL(fileURLWithPath: expected.path)
            guard let path = reference.filePathURL,
                  let identity = CFURLCreateFileReferenceURL(nil, fresh as CFURL, nil)?.takeRetainedValue() else {
                print("Shelf filePathURL or expected reference unavailable, native \(reference.isFileReferenceURL())")
                return false
            }
            let sameParent = path.deletingLastPathComponent().resolvingSymlinksInPath().path
                == expected.deletingLastPathComponent().resolvingSymlinksInPath().path
            let sameName = path.lastPathComponent == expected.lastPathComponent
            let sameFile = CFEqual(reference as CFURL, identity)
            guard sameParent, sameName, sameFile else {
                print("Shelf open matches parent \(sameParent), name \(sameName), reference \(sameFile)")
                return false
            }
            return true
        }

        @objc func openURL(_ reference: NSURL, configuration: OpenConfiguration,
                           completionHandler: ((NSRunningApplication?, Error?) -> Void)?) {
            precondition(Thread.isMainThread && configuration.activates)
            openedURLs.append(reference)
        }

        @objc func openURLs(_ references: NSArray, withApplicationAtURL application: NSURL,
                            configuration: OpenConfiguration,
                            completionHandler: ((NSRunningApplication?, Error?) -> Void)?) {
            precondition(Thread.isMainThread && configuration.activates)
            self.application = application
            openedURLs = references as! [NSURL]
        }

        @objc func activateFileViewerSelectingURLs(_ references: NSArray) {
            precondition(Thread.isMainThread)
            revealed = references as! [NSURL]
        }
    }
    enum ShelfTooltipPopover {
        static let shared = Popover()
        struct Popover { func hide() {} }
    }
    enum QuickToolHUD {
        static func show(icon: String, message: String) {}
    }
    struct L10n {
        static let shared = L10n()
        var s: Self { self }
        let shelfFileMissing = "Missing"
    }

    /// Real view attachment and pasteboard items, without an interactive drag.
    class TileState: NSView {
        var item: Service.Item
        let isSelected: Bool
        let isExpanded: Bool
        let isPinned: Bool
        let iconView = NSImageView()
        var closeButton: NSButton!
        var pinBadge: NSImageView?
        var expandButton: NSButton?
        var mouseDownPoint: NSPoint = .zero
        var mouseDownModifiers: AppKit.NSEvent.ModifierFlags = []
        var handlingControlClick = false
        var menuClicks = 0
        func presentContextMenu(with event: NSEvent) { menuClicks += 1 }
        var didDrag = false
        var draggedIDs: [UUID] = []
        var pendingDragEvent: NSEvent?
        var pendingDragID: UUID?
        var dragPreparation: DispatchWorkItem?
        var draggingItems: [NSDraggingItem] = []
        var replacementsAtStart = -1
        var sessionStarts = 0
        init(item: Service.Item, isSelected: Bool, isExpanded: Bool, isPinned: Bool) {
            self.item = item
            self.isSelected = isSelected
            self.isExpanded = isExpanded
            self.isPinned = isPinned
            super.init(frame: CGRect(origin: .zero, size: ShelfTilesView.tileSize))
            buildSubviews()
        }
        required init?(coder: NSCoder) { fatalError() }
        convenience init(item: Service.Item) {
            self.init(item: item, isSelected: false, isExpanded: false, isPinned: false)
            standaloneWindow.contentView = self
        }
        @objc func toggleBatchExpansion() { preconditionFailure() }
        var actionFiles: ShelfMenuFiles?
        @objc func removeSelf() { preconditionFailure() }
        func beginDraggingSession(with items: [NSDraggingItem], event: NSEvent, source: AnyObject) {
            sessionStarts += 1
            replacementsAtStart = Service.shared.replacements.count
            draggingItems = items
        }
    }

    static func dragItems(_ ids: [UUID]) -> [Service.Item] {
        ids.map { Service.Item(id: $0, payload: .text("note"), title: "note", icon: NSImage(), isImage: false) }
    }

    enum UserDefaults {
        static var standard = Store()
        struct Store {
            var closeAfterDrop = true
            var removeAfterDrop = true
            func bool(forKey key: String) -> Bool {
                key == DefaultsKey.shelfCloseAfterDrop ? closeAfterDrop
                    : key == DefaultsKey.shelfRemoveAfterDrop && removeAfterDrop
            }
        }
    }

    final class NotchService {
        static var shared = NotchService()
        var presentationWindow: Window? = window()
        var expanded = true
        var selected: NotchModule = .files
        var showingAppPanel = false
        var showingSections = false
        var pinned = false
        var heldDrag = false
        var closures = 0
        var dragMoves: [CGPoint] = []
        func fileDragChanged(_ active: Bool, internalDrag: Bool) { heldDrag = active && internalDrag }
        func shelfDragMoved(to point: CGPoint) { dragMoves.append(point) }
        func collapse() {
            precondition(!heldDrag, "release the drag before trying to collapse")
            closures += 1
            expanded = false
        }
    }

    static func reset() {
        UserDefaults.standard = UserDefaults.Store()
        NotchService.shared = NotchService()
        Service.shared = Service()
        NSEvent.pressedMouseButtons = 1
        ShelfMenuSupport.duringLookup = nil
        NSWorkspace.shared.openedURLs = []
        NSWorkspace.shared.application = nil
        NSWorkspace.shared.revealed = []
    }
}

enum ShelfDragCompletionTests {
    private typealias Context = ShelfDragCompletionContract

    static func run(_ suite: TestSuite) {
        _ = NSApplication.shared
        for pinned in [false, true] {
            for close in [false, true] {
                for accepted in [false, true] {
                    for merged in [false, true] {
                        Context.reset()
                        let service = Context.Service()
                        let notch = Context.NotchService.shared
                        notch.pinned = pinned
                        service.isPinned = !pinned
                        Context.UserDefaults.standard.closeAfterDrop = close
                        let id = UUID()
                        service.beginInternalDrag(items: Context.dragItems([id]), from: notch.presentationWindow, containsPackageContent: false)
                        service.internalDragWasMerged = merged
                        suite.expect(notch.heldDrag, "a drag from the notch holds its working surface")
                        service.completeInternalDrag(dropAccepted: accepted)
                        let transferred = accepted && !merged
                        suite.expect(notch.closures == (transferred && close && !pinned ? 1 : 0),
                               "notch completion honors accepted drops, local merges, its pin and the close preference")
                        suite.expect(service.removed == (transferred ? [id] : []) && !notch.heldDrag
                               && service.internalDragWindow == nil && service.activeInternalDragIDs.isEmpty
                               && !service.internalDragHoldsPackageContent,
                               "completion preserves removal policy and always releases the drag's source")
                        suite.expect(service.floatingClosures == 0 && service.dockedClosures == 0,
                               "closing an embedded shelf leaves the separate presentations alone")
                    }
                }
            }
        }

        reorderAndUngroup(suite)

        for docked in [false, true] {
            Context.reset()
            let service = Context.Service()
            let notch = Context.NotchService.shared
            let source = Context.window()
            if docked { service.dockedPanel = source } else { service.panel = source }
            service.isVisible = !docked
            service.dockedVisible = docked
            notch.pinned = true
            Context.UserDefaults.standard.removeAfterDrop = false
            service.beginInternalDrag(items: Context.dragItems([UUID()]), from: source, containsPackageContent: false)
            suite.expect(!notch.heldDrag, "a separate shelf cannot hold an unrelated notch open")
            service.completeInternalDrag(dropAccepted: true)
            suite.expect(service.floatingClosures == (docked ? 0 : 1) && service.dockedClosures == (docked ? 1 : 0)
                   && notch.closures == 0 && service.removed.isEmpty,
                   "separate shelf completion retains its own close, pin and removal behavior")
        }

        // Only a tile dragged from the island tells it where the drag is, and
        // only while the drag lasts.
        for fromNotch in [false, true] {
            Context.reset()
            let service = Context.Service()
            let notch = Context.NotchService.shared
            let source = fromNotch ? notch.presentationWindow! : Context.window()
            if !fromNotch { service.panel = source; service.isVisible = true }
            service.internalDragMoved(to: CGPoint(x: 1, y: 1))
            service.beginInternalDrag(items: Context.dragItems([UUID()]), from: source, containsPackageContent: false)
            service.internalDragMoved(to: CGPoint(x: 2, y: 2))
            service.completeInternalDrag(dropAccepted: false)
            service.internalDragMoved(to: CGPoint(x: 3, y: 3))
            suite.expect(notch.dragMoves == (fromNotch ? [CGPoint(x: 2, y: 2)] : []),
                   "only a drag from the island, while it lasts, can move the island aside")
        }

        Context.reset()
        let pinnedService = Context.Service()
        let pinnedID = UUID(), looseID = UUID()
        pinnedService.pinnedIDs = [pinnedID]
        pinnedService.beginInternalDrag(items: Context.dragItems([pinnedID, looseID]), from: Context.window(), containsPackageContent: false)
        pinnedService.completeInternalDrag(dropAccepted: true)
        suite.expect(pinnedService.removed == [looseID],
               "a pinned shelf item survives a drag-out that removes the rest")

        for changedSurface in 0..<5 {
            Context.reset()
            let service = Context.Service()
            let notch = Context.NotchService.shared
            let source = notch.presentationWindow!
            service.panel = Context.window()
            service.isVisible = true
            service.beginInternalDrag(items: Context.dragItems([UUID()]), from: source, containsPackageContent: false)
            switch changedSurface {
            case 0: notch.selected = .music
            case 1: notch.showingSections = true
            case 2: notch.showingAppPanel = true
            case 3: notch.expanded = false
            default: notch.presentationWindow = Context.window(); notch.heldDrag = false
            }
            service.completeInternalDrag(dropAccepted: true)
            suite.expect(notch.closures == 0 && service.floatingClosures == 0,
                   "an old drag cannot close a different destination or a replacement notch window")
        }
        let controlTile = Context.Tile(item: Context.dragItems([UUID()])[0])
        let initialSelection = Context.Service.shared.selection
        let control = Context.NSEvent(modifierFlags: [.control])
        controlTile.mouseDown(with: control)
        controlTile.mouseDragged(with: control)
        controlTile.mouseUp(with: control)
        suite.expect(controlTile.menuClicks == 1 && controlTile.draggingItems.isEmpty && !controlTile.handlingControlClick
                     && Context.Service.shared.selection == initialSelection,
                     "a control click consumes its drag and release without toggling selection")
        fileDragProtection(suite)
    }

    private static func reorderAndUngroup(_ suite: TestSuite) {
        Context.reset()
        do {
            let ids = (0..<4).map { _ in UUID() }
            let service = Context.Service()
            service.items = Context.dragItems(ids)
            service.pinnedIDs = [ids[2]]
            service.beginInternalDrag(items: [service.items[2]],
                                      from: Context.NotchService.shared.presentationWindow,
                                      containsPackageContent: false)
            suite.expect(service.tileDropPlacement(for: ids[0], dragToReorder: false) == .merge,
                         "the original stack action remains available across the whole tile")
            suite.expect(service.tileDropPlacement(for: ids[0], dragToReorder: true) == .before,
                         "moving backward targets the slot before the hovered tile")
            suite.expect(service.tileDropPlacement(for: ids[2], dragToReorder: true) == nil,
                         "a rejected reorder cannot turn into a stack")
            suite.expect(service.previewSlots(relativeTo: ids[0], placement: .before) == [nil, ids[0], ids[1], ids[3]]
                         && service.items.map(\.id) == ids && service.removed.isEmpty,
                         "hover shifts the intervening tiles without changing the shelf")
            suite.expect(service.reorderInternalDrag(relativeTo: ids[0], placement: .before),
                         "a leading-edge drop reorders the top-level shelf items")
            service.completeInternalDrag(dropAccepted: true)
            suite.expect(service.tileDropPlacement(for: ids[0], dragToReorder: true) == .merge,
                         "external drops keep the existing merge behavior in either mode")
            suite.expect(service.removed.isEmpty && service.protectedIDs == [ids[2]]
                         && service.items.map(\.id) == [ids[2], ids[0], ids[1], ids[3]],
                         "an accepted reorder completes without removing items or changing pin rules")
        }

        do {
            let ids = (0..<5).map { _ in UUID() }
            let service = Context.Service()
            service.items = Context.dragItems(ids)
            service.beginInternalDrag(items: [service.items[3], service.items[1]], from: nil, containsPackageContent: false)
            suite.expect(service.previewSlots(relativeTo: ids[4], placement: .after) == [ids[0], ids[2], ids[4], nil, nil],
                         "multi-item hover opens a contiguous gap in the next column")
            suite.expect(service.previewSlots(relativeTo: ids[0], placement: .merge) == nil,
                         "merging does not shift tiles")
            service.completeInternalDrag(dropAccepted: false)
            suite.expect(service.items.map(\.id) == ids && service.removed.isEmpty,
                         "cancelling a preview keeps all items in their original slots")
            service.beginInternalDrag(items: [service.items[3], service.items[1]], from: nil, containsPackageContent: false)
            suite.expect(service.reorderInternalDrag(relativeTo: ids[4], placement: .after)
                         && service.items.map(\.id) == [ids[0], ids[2], ids[4], ids[1], ids[3]],
                         "committing the preview preserves shelf order even when selection order differs")
            service.completeInternalDrag(dropAccepted: true)
            service.items = Context.dragItems(ids)
            service.beginInternalDrag(items: [service.items[1]], from: nil, containsPackageContent: false)
            suite.expect(!service.reorderInternalDrag(relativeTo: ids[1], placement: .before)
                         && !service.reorderInternalDrag(relativeTo: ids[2], placement: .merge),
                         "neither a self-drop nor a merge commits a reorder")
            suite.expect(service.reorderInternalDrag(relativeTo: ids[2], placement: .after)
                         && service.items.map(\.id) == [ids[0], ids[2], ids[1], ids[3], ids[4]],
                         "a diagonal drag crosses the column break")
            service.completeInternalDrag(dropAccepted: true)
        }

        do {
            let service = Context.Service()
            let leaves = Context.dragItems((0..<5).map { _ in UUID() })
            let group = service.batchItem(children: Array(leaves[1...3]))
            service.items = [leaves[0], group, leaves[4]]
            service.pinnedIDs = [group.id]
            service.ungroup(group.id)
            suite.expect(service.items == leaves && service.pinnedIDs == Set(leaves[1...3].map(\.id)),
                         "ungroup keeps order and transfers a pile's pin to its files")
            service.undoFilesEdit()
            suite.expect(service.items == [leaves[0], group, leaves[4]] && service.pinnedIDs == [group.id],
                         "undo restores a collapsed pile with its original pin")
            service.toggleBatchExpansion(group.id)
            service.beginInternalDrag(items: [leaves[0], leaves[2]], from: nil, containsPackageContent: false)
            suite.expect(service.tileDropPlacement(for: leaves[4].id, dragToReorder: true) == nil
                         && !service.reorderInternalDrag(relativeTo: leaves[4].id, placement: .after),
                         "a mixed-level selection cannot implicitly split a group")
            service.completeInternalDrag(dropAccepted: false)
            service.beginInternalDrag(items: [leaves[2]], from: nil, containsPackageContent: false)
            suite.expect(service.canExtractDrag && service.tileDropPlacement(for: leaves[4].id, dragToReorder: true) == .after
                         && service.tileDropPlacement(for: leaves[4].id, dragToReorder: false) == .merge,
                         "only reorder mode extracts a child")
            suite.expect(service.previewSlots(relativeTo: leaves[4].id, placement: .after)
                         == [leaves[0].id, group.id, leaves[1].id, leaves[3].id, leaves[4].id, nil]
                         && service.items[1].batchItems.count == 3, "hovering does not change the pile")
            suite.expect(service.reorderInternalDrag(relativeTo: leaves[4].id, placement: .after),
                         "a visible child can leave its pile")
            service.completeInternalDrag(dropAccepted: true)
            suite.expect(service.removed.isEmpty && service.items[1].batchItems == [leaves[1], leaves[3]]
                         && service.items.last == leaves[2] && service.pinnedIDs == [group.id, leaves[2].id],
                         "extraction preserves the remaining pile and bypasses external drop removal")
            service.undoFilesEdit()
            suite.expect(service.items[1].batchItems == group.batchItems && service.expandedBatches == [group.id],
                         "undo restores the original expanded pile")
            service.beginInternalDrag(items: [leaves[3], leaves[2]], from: nil, containsPackageContent: false)
            suite.expect(service.reorderInternalDrag(relativeTo: leaves[0].id, placement: .before),
                         "several files can leave a pile together")
            service.completeInternalDrag(dropAccepted: true)
            suite.expect(service.items == [leaves[2], leaves[3], leaves[0], leaves[1], leaves[4]]
                         && service.expandedBatches.isEmpty && service.pinnedIDs == Set(leaves[1...3].map(\.id)),
                         "the last remaining item replaces the pile without losing its pin")
        }

        do {
            let service = Context.Service()
            let leaves = Context.dragItems((0..<3).map { _ in UUID() })
            let inner = service.batchItem(children: Array(leaves.prefix(2)))
            let outer = service.batchItem(children: [inner, leaves[2]])
            service.items = [outer]
            service.pinnedIDs = [inner.id]
            service.expandedBatches = [outer.id, inner.id]
            service.beginInternalDrag(items: [leaves[0]], from: nil, containsPackageContent: false)
            suite.expect(service.reorderInternalDrag(relativeTo: outer.id, placement: .after),
                         "a child can leave a nested pile at the end of the strip")
            service.completeInternalDrag(dropAccepted: true)
            suite.expect(service.items.first?.batchItems == [leaves[1], leaves[2]]
                         && service.pinnedIDs == [leaves[0].id, leaves[1].id],
                         "dissolving a nested pin protects both children without pinning siblings")
        }
    }

    private static func click(_ tile: Context.Tile, _ count: Int, flags: NSEvent.ModifierFlags = []) {
        let event = Context.NSEvent(clickCount: count, modifierFlags: flags)
        tile.mouseDown(with: event)
        tile.mouseUp(with: event)
    }

    /// Flush both queues even when no open is expected.
    private static func finishClicks(_ suite: TestSuite) {
        Context.Service.fileResolutionQueue.sync {}
        var delivered = false
        DispatchQueue.main.async { delivered = true }
        drain { delivered && Context.Service.shared.pendingFileActions.count == 0 }
        suite.expect(delivered && Context.Service.shared.pendingFileActions.count == 0,
                     "the click completes and releases its request")
    }

    static func tileClickOpening(_ suite: TestSuite) {
        _ = NSApplication.shared
        let selector = #selector(AppKit.NSWorkspace.open(_:configuration:completionHandler:))
        suite.expect(selector == #selector(Context.NSWorkspace.openURL(_:configuration:completionHandler:))
                     && AppKit.NSWorkspace.instancesRespond(to: selector),
                     "the simulated workspace receives AppKit's public asynchronous open selector")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("vorss-shelf-open-tests-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let first = root.appendingPathComponent("a.txt")
            let second = root.appendingPathComponent("b.txt")
            try Data("a".utf8).write(to: first)
            try Data("b".utf8).write(to: second)
            func item(_ url: URL, id: UUID = UUID(), bookmark: Data? = nil) -> Context.Service.Item {
                Context.Service.Item(id: id, payload: .file(url), title: url.lastPathComponent,
                                     icon: NSImage(), isImage: false, bookmark: bookmark)
            }
            Context.reset()
            let a = item(first)
            let b = item(second, bookmark: try second.bookmarkData())
            let service = Context.Service.shared
            let workspace = Context.NSWorkspace.shared
            for choice in ["cancel", "replace again", "accept"] {
                let url = root.appendingPathComponent("\(UUID()).txt")
                try Data("old".utf8).write(to: url)
                let original = item(url, bookmark: ShelfFileResolution.bookmark(for: url))
                service.items = [original]
                let tile = Context.Tile(item: original)
                try fm.removeItem(at: url)
                try Data("new".utf8).write(to: url)
                var prompted = false
                service.confirmReplacement = { proposed in
                    prompted = proposed == url
                    if choice == "replace again" { try? Data("third".utf8).write(to: url, options: .atomic) }
                    return choice != "cancel"
                }
                click(tile, 1)
                click(tile, 2)
                finishClicks(suite)
                let accepted = choice == "accept"
                suite.expect(prompted && (accepted ? workspace.openedFile(url) : workspace.openedURLs.isEmpty)
                             && service.replacements.map(\.id) == (accepted ? [original.id] : []),
                             "only explicit consent for the same replacement can open and renew a tile (\(choice))")
                workspace.openedURLs = []
                service.replacements = []
            }
            service.confirmReplacement = { _ in false }
            service.items = [a, b]
            service.selection = [a.id]
            let window = Context.window()
            let scroll = NSScrollView(frame: window.frame)
            let document = NSView()
            window.contentView = scroll
            scroll.documentView = document
            let coordinator = Context.ShelfTilesView.Coordinator()
            func rebuild() -> Context.Tile {
                Context.ShelfTilesView.rebuildTiles(scroll: scroll, items: service.items, selection: service.selection,
                                                    expandedBatches: [], pinnedIDs: [], coordinator: coordinator)
                return document.subviews[1] as! Context.Tile
            }
            let original = rebuild()
            click(original, 1)
            let tile = rebuild()
            suite.expect(original !== tile && original.window == nil && service.selection == [a.id, b.id],
                         "the first click rebuilds the selected tile with the same ID")
            let gate = DispatchSemaphore(value: 0)
            Context.Service.fileResolutionQueue.async { _ = gate.wait(timeout: .now() + 3) }
            click(tile, 2)
            suite.expect(workspace.openedURLs.isEmpty && service.pendingFileActions.count == 1,
                         "mouse-up returns with the file still waiting on the resolution queue")
            click(tile, 3)
            gate.signal()
            finishClicks(suite)
            suite.expect(workspace.openedFile(second)
                         && service.selection == [a.id, b.id],
                         "a triple click opens only the clicked file once and leaves the selection intact")
            workspace.openedURLs = []
            guard let origin = ShelfActionOrigin(tile) else {
                suite.expect(false, "the clicked tile provides a menu origin")
                return
            }
            service.resolveTileMenu(startingAt: b, from: origin, event: Context.NSEvent()) { files, _, _ in
                tile.actionFiles = files
                tile.openFiles()
            }
            drain { !workspace.openedURLs.isEmpty }
            suite.expect(workspace.openedURLs.map { $0.filePathURL?.standardizedFileURL }
                         == [first, second].map(\.standardizedFileURL)
                         && workspace.openedURLs.allSatisfy { $0.isFileReferenceURL() }
                         && service.selection == [a.id, b.id],
                         "Open preserves the selection and binds both path-only and legacy files to references")
            workspace.openedURLs = []

            let replacement = item(first, id: b.id)
            for other in [a, replacement, item(second, id: b.id, bookmark: try first.bookmarkData())] {
                service.items = [b]
                click(Context.Tile(item: b), 1)
                service.items = [other]
                click(Context.Tile(item: other), 2)
                finishClicks(suite)
                suite.expect(workspace.openedURLs.isEmpty, "a different file between clicks cannot inherit the first click")
                workspace.openedURLs = []
            }

            let imageURL = root.appendingPathComponent("preview.png")
            try Data("image".utf8).write(to: imageURL)
            let image = Context.Service.Item(payload: .file(imageURL), title: imageURL.lastPathComponent,
                                             icon: NSImage(), isImage: true, bookmark: try imageURL.bookmarkData())
            let marked = Context.Tile(item: image, isSelected: true, isExpanded: false, isPinned: true)
            suite.expect(marked.iconView.registeredDraggedTypes.isEmpty, "thumbnails leave drop routing to their tile")
            suite.expect(marked.subviews.compactMap { $0 as? NSImageView }.allSatisfy { $0.registeredDraggedTypes.isEmpty },
                         "selection and pin badges cannot interrupt a tile drag")

            let text = item(first, bookmark: try first.bookmarkData())
            let group = service.batchItem(id: text.id, children: [text, image])
            let firstFile = group.batchItems[0]
            suite.expect(group.id == text.id && firstFile.id != group.id && firstFile.bookmark == text.bookmark
                         && group.batchItems[1].id == image.id, "a promoted or restored pile cannot shadow its first file")
            let previewWindow = Context.window()
            for (entry, url) in [(image, imageURL), (firstFile, first)] {
                service.items = entry == image ? [image] : [group]
                service.selection = []
                if entry == firstFile { service.toggleBatchExpansion(group.id) }
                let tile = Context.Tile(item: entry, isSelected: false, isExpanded: false, isPinned: false)
                let document = Context.ShelfTilesView.FlippedView(frame: tile.frame)
                document.addSubview(tile)
                previewWindow.contentView = document
                var previewed: (UUID, URL)?
                document.filePreviewCallback = { previewed = ($0, $1) }
                for enabled in [true, false] {
                    if !enabled { document.filePreviewCallback = nil }
                    previewed = nil
                    click(tile, 1)
                    click(tile, 2)
                    finishClicks(suite)
                    let correctPreview = previewed?.0 == entry.id && previewed?.1.standardizedFileURL == url.standardizedFileURL
                    if enabled {
                        suite.expect(correctPreview && workspace.openedURLs.isEmpty, "Quick Look previews \(entry.title) in place")
                    } else {
                        suite.expect(previewed == nil && workspace.openedFile(url), "Quick Look off opens \(entry.title) externally")
                    }
                    workspace.openedURLs = []
                }
            }
            service.expandedBatches = []

            service.items = [a, b]
            let target = Context.Tile(item: b)
            for flags: NSEvent.ModifierFlags in [.shift, .command, .option, .control] {
                service.selection = [a.id]
                service.selectionAnchor = a.id
                click(target, 1, flags: flags)
                click(target, 2, flags: flags)
                finishClicks(suite)
                let selected: Set<UUID> = flags == .shift ? [a.id, b.id] : [a.id]
                suite.expect(workspace.openedURLs.isEmpty && service.selection == selected
                             && (flags != .control || target.menuClicks == 2),
                             "modified clicks keep their selection or menu behavior")
                workspace.openedURLs = []
            }
            click(target, 1)
            var drag = Context.NSEvent(clickCount: 2)
            target.mouseDown(with: drag)
            drag.locationInWindow.x += 10
            target.mouseDragged(with: drag)
            let preparation = target.dragPreparation
            target.mouseUp(with: drag)
            finishClicks(suite)
            suite.expect(preparation?.isCancelled == true && target.pendingDragID == nil && target.sessionStarts == 0
                         && workspace.openedURLs.isEmpty, "a drag on the second click cancels pending work without opening")
            target.beginItemDrag(with: drag)
            let interrupted = target.dragPreparation
            click(target, 2, flags: .control)
            finishClicks(suite)
            suite.expect(interrupted?.isCancelled == true && target.pendingDragID == nil && target.sessionStarts == 0
                         && workspace.openedURLs.isEmpty, "a control click cancels an earlier drag still being prepared")

            enum Change: CaseIterable { case removed, payload, bookmark, hidden, reopened, detached, collapsed }
            for change in Change.allCases {
                service.items = [b]
                let source = Context.Tile(item: b)
                click(source, 1)
                click(source, 2)
                // Allow the disk walk to finish, but hold its main-queue delivery.
                Context.Service.fileResolutionQueue.sync {}
                switch change {
                case .removed: service.items = []
                case .payload: service.items = [replacement]
                case .bookmark: service.items = [item(second, id: b.id, bookmark: try first.bookmarkData())]
                case .hidden: source.isHidden = true
                case .reopened: Context.standaloneWindow.shelfPresentationID = UUID()
                case .detached: Context.standaloneWindow.contentView = nil
                case .collapsed:
                    service.items = [.init(payload: .batch([a, b]), title: "Pile", icon: NSImage(), isImage: false)]
                }
                finishClicks(suite)
                suite.expect(workspace.openedURLs.isEmpty && service.removed.isEmpty && service.replacements.isEmpty,
                             "a delayed click cannot act after \(change)")
                workspace.openedURLs = []
            }

            var remote = URLComponents(url: second, resolvingAgainstBaseURL: false)!
            remote.host = "example.invalid"
            for scheme in ["https", "file"] {
                remote.scheme = scheme
                let crafted = item(remote.url!, bookmark: b.bookmark)
                service.items = [crafted]
                let source = Context.Tile(item: crafted)
                click(source, 1)
                click(source, 2)
                finishClicks(suite)
                suite.expect(workspace.openedURLs.isEmpty, "a \(scheme) URL with a remote host cannot reuse a local path")
                workspace.openedURLs = []
            }

            remote.scheme = "https"
            let link = Context.Service.Item(payload: .link(remote.url!), title: "Link", icon: NSImage(), isImage: false)
            service.items = [link]
            let linkTile = Context.Tile(item: link)
            click(linkTile, 1)
            click(linkTile, 2)
            finishClicks(suite)
            suite.expect(!service.selection.contains(link.id) && workspace.openedURLs.isEmpty,
                         "a link keeps its two selection toggles")
            let pile = Context.Service.Item(payload: .batch([a, b]), title: "Files", icon: NSImage(), isImage: false)
            service.items = [pile]
            let pileTile = Context.Tile(item: pile)
            click(pileTile, 1)
            click(pileTile, 2)
            finishClicks(suite)
            suite.expect(service.expandedBatches == [pile.id] && workspace.openedURLs.isEmpty,
                         "a pile expands without opening any files")
            let island = Context.NotchService.shared.presentationWindow!
            let child = Context.Tile(item: b)
            island.contentView = child
            click(child, 1)
            click(child, 2)
            island.shelfPresentationID = UUID()
            finishClicks(suite)
            suite.expect(workspace.openedURLs.isEmpty, "closing the island expires the original click")
            workspace.openedURLs = []
            let moved = root.appendingPathComponent("renamed.txt")
            try fm.moveItem(at: second, to: moved)
            click(child, 1)
            click(child, 2)
            finishClicks(suite)
            suite.expect(workspace.openedFile(moved)
                         && service.replacements.map(\.id) == [b.id],
                         "a fresh island click opens and heals only the renamed child in an expanded pile")
            workspace.openedURLs = []
            service.replacements = []
            try fm.moveItem(at: moved, to: second)

            service.items = [b]
            let waiting = DispatchSemaphore(value: 0)
            Context.Service.fileResolutionQueue.async { _ = waiting.wait(timeout: .now() + 3) }
            click(child, 1)
            click(child, 2)
            try fm.moveItem(at: second, to: moved)
            try Data("replacement".utf8).write(to: second)
            waiting.signal()
            finishClicks(suite)
            suite.expect(workspace.openedURLs.isEmpty && service.replacements.isEmpty,
                         "a new occupant of the bookmarked path cannot receive the pending open")
            workspace.openedURLs = []
            try fm.removeItem(at: second)
            try fm.moveItem(at: moved, to: second)
            let fresh = item(second, bookmark: ShelfFileResolution.bookmark(for: second))
            service.items = [fresh]
            let late = Context.Tile(item: fresh)
            click(late, 1)
            click(late, 2)
            Context.Service.fileResolutionQueue.sync {}
            try fm.moveItem(at: second, to: moved)
            try Data("another file".utf8).write(to: second)
            finishClicks(suite)
            suite.expect(workspace.openedFile(moved),
                         "the handoff stays bound to the original file if its path changes after resolution")
            suite.expect(workspace.openedURLs.first?.isFileReferenceURL() == true,
                         "the workspace receives a native file reference even with a path-converting Swift bridge")
            // Launch Services can consume the reference after the open call returns.
            let final = root.appendingPathComponent("final.txt")
            try fm.moveItem(at: moved, to: final)
            try Data("third file".utf8).write(to: moved)
            suite.expect(workspace.openedURLs.map { $0.filePathURL?.resolvingSymlinksInPath() }
                         == [final.resolvingSymlinksInPath()],
                         "a later rename and replacement cannot redirect the reference held by the workspace")
            workspace.openedURLs = []
            click(late, 1)
            click(late, 2)
            finishClicks(suite)
            suite.expect(workspace.openedURLs.isEmpty, "a second click sequence rejects the replacement at the saved path")
            try restoredFileClicks(suite, in: root)
            try restoredPathOnlyFile(suite, in: root)
            try fileIdentityChecks(suite, in: root)
            try menuFileIdentity(suite, in: root)
            try menuBatchResolution(suite, in: root)
        } catch {
            suite.expect(false, "shelf tile open fixture failed: \(error)")
        }
    }

    private static func menuFileIdentity(_ suite: TestSuite, in root: URL) throws {
        for selector in [#selector(AppKit.NSWorkspace.open(_:withApplicationAt:configuration:completionHandler:)),
                         #selector(AppKit.NSWorkspace.activateFileViewerSelecting(_:))] {
            suite.expect(AppKit.NSWorkspace.instancesRespond(to: selector)
                         && Context.NSWorkspace.instancesRespond(to: selector),
                         "the menu uses the public workspace selector \(selector)")
        }
        let fm = FileManager.default
        let app = root.appendingPathComponent("Viewer.app")
        enum Change: CaseIterable { case lookup, tracking, deleted, bookmark, session, selection, switchTile }
        for change in Change.allCases {
            Context.reset()
            let service = Context.Service.shared
            let workspace = Context.NSWorkspace.shared
            let original = root.appendingPathComponent("menu-\(change).png")
            let renamed = original.appendingPathExtension("moved")
            let sibling = root.appendingPathComponent("sibling-\(change).png")
            try Data("original".utf8).write(to: original)
            try Data("sibling".utf8).write(to: sibling)
            func file(_ url: URL, id: UUID = UUID(), bookmark: Data? = nil) -> Context.Service.Item {
                .init(id: id, payload: .file(url), title: url.lastPathComponent, icon: NSImage(),
                      isImage: true, bookmark: bookmark)
            }
            let first = file(original, bookmark: ShelfFileResolution.bookmark(for: original))
            let second = file(sibling, bookmark: try sibling.bookmarkData())
            let missing = file(root.appendingPathComponent("missing.png"))
            let batch = Context.Service.Item(payload: .batch([missing, first]), title: "Pile",
                                             icon: NSImage(), isImage: false)
            service.items = [batch, second]
            service.selection = change == .switchTile ? [batch.id] : [batch.id, second.id]
            let tile = Context.Tile(item: batch)
            guard let origin = ShelfActionOrigin(tile) else {
                suite.expect(false, "a collapsed batch has a menu origin")
                return
            }
            func replace() throws {
                try fm.moveItem(at: original, to: renamed)
                try Data("substitute".utf8).write(to: original)
            }
            if change == .lookup {
                Context.ShelfMenuSupport.duringLookup = { url in
                    if url == original { try? replace() }
                }
            }
            service.resolveTileMenu(startingAt: batch, from: origin, event: Context.NSEvent()) { files, _, _ in
                tile.actionFiles = files
            }
            drain { tile.actionFiles != nil }
            guard let files = tile.actionFiles else {
                suite.expect(false, "the \(change) menu arrived")
                continue
            }
            switch change {
            case .lookup: break
            case .tracking: try replace()
            case .deleted:
                try fm.removeItem(at: original)
                try Data("substitute".utf8).write(to: original)
            case .bookmark: service.items[1] = file(sibling, id: second.id, bookmark: first.bookmark)
            case .session: Context.standaloneWindow.shelfPresentationID = UUID()
            case .selection: service.selection = [batch.id]
            case .switchTile: service.selection = [second.id]
            }
            tile.openFiles()
            let opened = workspace.openedURLs
            workspace.openedURLs = []
            files.open(using: workspace, with: app)
            files.reveal(using: workspace)
            let deliveries = [opened, workspace.openedURLs, workspace.revealed, files.currentReferences]
            if [.bookmark, .session, .selection, .switchTile].contains(change) {
                suite.expect(deliveries.allSatisfy { $0.isEmpty } && workspace.application == nil,
                             "a \(change) change invalidates the entire menu before dispatch")
                continue
            }
            let expected = change == .deleted ? nil : renamed.resolvingSymlinksInPath()
            suite.expect(workspace.application == app as NSURL && deliveries.allSatisfy { targets in
                targets.count == 2 && targets.allSatisfy { $0.isFileReferenceURL() }
                    && targets[0].filePathURL?.resolvingSymlinksInPath() == expected
                    && targets[1].filePathURL?.resolvingSymlinksInPath() == sibling.resolvingSymlinksInPath()
            }, "a \(change) change cannot redirect a batch, shift a missing leaf or substitute a different file")
        }
    }

    private static func menuBatchResolution(_ suite: TestSuite, in root: URL) throws {
        let first = root.appendingPathComponent("path-only.png")
        let moved = root.appendingPathComponent("path-only-moved.png")
        let second = root.appendingPathComponent("next.png")
        let unavailable = root.appendingPathComponent("provider.png")
        try Data("original".utf8).write(to: first)
        try Data("second".utf8).write(to: second)
        let candidates: [ShelfFileResolution.Candidate] = [
            .init(id: UUID(), url: unavailable),
            .init(id: UUID(), url: first),
            .init(id: UUID(), url: second, bookmark: Data([1, 2, 3])),
            .init(shelving: second)
        ]
        var swapped = false
        let result = ShelfFileResolution.resolve(candidates, bindMenuFiles: true, presence: { path in
            if path == second.path, !swapped {
                do {
                    try FileManager.default.moveItem(at: first, to: moved)
                    try Data("replacement".utf8).write(to: first)
                    swapped = true
                } catch {
                    suite.expect(false, "could not replace the first file during the batch: \(error)")
                }
            }
            // A provider can report a path as present without supplying a reference.
            return .present
        })
        let files = ShelfMenuFiles(result, isCurrent: { true })
        try Data("late occupant".utf8).write(to: unavailable)
        let references = files.currentReferences
        suite.expect(swapped && files.urls == [first, second] && result.missingIDs.isEmpty
                     && references.allSatisfy { $0.isFileReferenceURL() }
                     && references.map { $0.filePathURL?.standardizedFileURL }
                         == [moved, second].map(\.standardizedFileURL),
                     "the menu binds each file before the next lookup and skips unverifiable identities")
        let drag = ShelfFileResolution.resolve(candidates)
        suite.expect(drag.living.map(\.id) == candidates.map(\.id),
                     "a menu's reference requirement does not remove path-only files from ordinary drags")
    }

    private static func fileIdentityChecks(_ suite: TestSuite, in root: URL) throws {
        let fm = FileManager.default
        let workspace = Context.NSWorkspace.shared
        func doubleClick(_ url: URL) {
            Context.reset()
            let item = Context.Service.Item(payload: .file(url), title: url.lastPathComponent,
                                            icon: NSImage(), isImage: false,
                                            bookmark: ShelfFileResolution.bookmark(for: url))
            Context.Service.shared.items = [item]
            let tile = Context.Tile(item: item)
            click(tile, 1)
            click(tile, 2)
            finishClicks(suite)
        }

        let path = root.path(percentEncoded: true)
        for raw in ["file://%FF\(path)", "file://%FF@localhost\(path)", "file://%FF:%FF@localhost\(path)",
                    "file://localhost:\(path)", "file://localhost:9999999999999999999999\(path)",
                    "file://[]\(path)", "file://localhost\(path)?%FF", "file://localhost\(path)#%FF"] {
            if let url = URL(string: raw) {
                suite.expect(!ShelfFileResolution.isLocalFile(url), "a malformed authority, query or fragment cannot pass as absent")
            }
        }
        for prefix in ["file:", "file://", "file://localhost"] {
            suite.expect(URL(string: prefix + path).map(ShelfFileResolution.isLocalFile) == true,
                         "a local path with the \(prefix) prefix is accepted")
        }
        for escape in ["%00", "%2F", "%2f", "%FF", "%C3%28"] {
            let literal = root.appendingPathComponent("Café \(escape) #\(UUID()).txt")
            try Data("literal".utf8).write(to: literal)
            doubleClick(literal)
            suite.expect(workspace.openedFile(literal), "a literal \(escape) in a filename opens normally")

            let raw = literal.absoluteString.replacingOccurrences(of: "%25", with: "%")
            if let malformed = URL(string: raw) {
                doubleClick(malformed)
                suite.expect(!ShelfFileResolution.isLocalFile(malformed) && workspace.openedURLs.isEmpty
                             && Context.Service.shared.replacements.isEmpty,
                             "an encoded \(escape) cannot stand in for its literal filename")
            }
        }

        // A path can briefly contain a different file while resolution
        // refreshes the bookmark, then name the original again at open time.
        let original = root.appendingPathComponent("original.txt")
        let moved = root.appendingPathComponent("moved.txt")
        let parked = root.appendingPathComponent("parked.txt")
        try Data("original".utf8).write(to: original)
        let candidate = ShelfFileResolution.Candidate(id: UUID(), url: original,
                                                       bookmark: ShelfFileResolution.bookmark(for: original))
        try fm.moveItem(at: original, to: moved)
        let found = candidate.bookmark.flatMap(ShelfPersistenceSupport.resolvedBookmarkPath)
        try fm.moveItem(at: moved, to: parked)
        try Data("replacement".utf8).write(to: moved)
        let raced = ShelfFileResolution.resolve([candidate], resolveBookmark: { _ in found })
        suite.expect(found != nil && raced.living.isEmpty && raced.missingIDs.isEmpty,
                     "a menu, share or drag cannot use or save a replacement and does not retire the tile")
        let saved = ShelfPersistedItem(id: candidate.id, kind: .file, title: "Original", path: original.path,
                                       bookmark: candidate.bookmark, pinned: true)
        let restored = ShelfPersistenceSupport.sanitized([saved], fileExists: fm.fileExists(atPath:),
                                                          resolveBookmark: { _ in found })
        suite.expect(restored == [saved], "restore preserves the original path and pin when the destination is replaced")
        let replacement = ShelfFileResolution.bookmark(for: URL(fileURLWithPath: moved.path))
        let stale = ShelfFileResolution.Result(living: [
            .init(id: candidate.id, url: moved, healed: true, bookmark: replacement)
        ])
        try fm.removeItem(at: moved)
        try fm.moveItem(at: parked, to: moved)
        suite.expect(replacement != nil && candidate.openingURL(in: stale) == nil,
                     "opening must not commit a replacement's bookmark after the original returns")
        let retry = ShelfFileResolution.resolve([candidate])
        suite.expect(candidate.openingURL(in: retry)?.filePathURL?.resolvingSymlinksInPath() == moved.resolvingSymlinksInPath(),
                     "a fresh resolution still opens the renamed original")
        let recovered = ShelfPersistenceSupport.sanitized(restored, fileExists: fm.fileExists(atPath:),
                                                          resolveBookmark: ShelfPersistenceSupport.resolvedBookmarkPath)
        suite.expect(recovered.first?.restoredFile?.url.standardizedFileURL == moved.standardizedFileURL
                     && recovered.first?.title == moved.lastPathComponent && recovered.first?.id == saved.id
                     && recovered.first?.bookmark == saved.bookmark && recovered.first?.pinned == true,
                     "restore can follow a verified rename without changing the saved identity")
    }

    private static func restoredPathOnlyFile(_ suite: TestSuite, in root: URL) throws {
        let url = root.appendingPathComponent("late.txt")
        let missing = ShelfFileResolution.Candidate(shelving: url)
        var child = Context.Service.Item(id: missing.id, payload: .file(url), title: "Late", icon: NSImage(),
                                         isImage: false, bookmark: missing.bookmark)
        let note = Context.Service.Item(payload: .text("note"), title: "Note", icon: NSImage(), isImage: false)
        for cycle in 1...2 {
            let batch = Context.Service.Item(payload: .batch([child, note]), title: "Pile", icon: NSImage(), isImage: false)
            let data = try JSONEncoder().encode([Context.Service.persistedItem(from: batch, pinnedIDs: [child.id])])
            if cycle == 1 { try Data("new occupant".utf8).write(to: url) }
            guard case let .items(decoded) = ShelfPersistenceSupport.load(data),
                  let children = ShelfPersistenceSupport.sanitized(decoded, fileExists: FileManager.default.fileExists(atPath:),
                      resolveBookmark: ShelfPersistenceSupport.resolvedBookmarkPath).first?.children,
                  children.count == 2, let file = children[0].restoredFile else {
                suite.expect(false, "a path-only item and its sibling survive restore")
                return
            }
            let result = ShelfFileResolution.resolve([file])
            suite.expect(file.id == missing.id && children[0].pinned == true && children[1].id == note.id
                         && file.bookmark == nil && result.livingURLs == [url] && file.openingURL(in: result) == nil,
                         "a path-only file stays draggable without acquiring an opening identity on restore \(cycle)")
            child = Context.Service.Item(id: file.id, payload: .file(file.url), title: children[0].title,
                                         icon: NSImage(), isImage: false, bookmark: file.bookmark)
        }
    }

    private static func restoredFileClicks(_ suite: TestSuite, in root: URL) throws {
        let fm = FileManager.default
        let folder = root.appendingPathComponent("Café #1", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let document = folder.appendingPathComponent("résumé #2.txt")
        try Data("file".utf8).write(to: document)
        let workspace = Context.NSWorkspace.shared
        let keys: Set<URLResourceKey> = [.creationDateKey, .volumeUUIDStringKey, .fileIdentifierKey]
        func check(_ url: URL, legacy: Bool, rename: Bool = false) throws {
            let mark = legacy ? try url.bookmarkData() : ShelfFileResolution.bookmark(for: url)
            let file = Context.Service.Item(payload: .file(url), title: url.lastPathComponent,
                                            icon: NSImage(), isImage: false, bookmark: mark)
            let data = try JSONEncoder().encode([Context.Service.persistedItem(from: file, pinnedIDs: [])])
            let target = rename ? folder.appendingPathComponent("moved #3.txt") : url
            if rename { try fm.moveItem(at: url, to: target) }
            guard case let .items(items) = ShelfPersistenceSupport.load(data),
                  let saved = ShelfPersistenceSupport.sanitized(items, fileExists: fm.fileExists(atPath:),
                      resolveBookmark: ShelfPersistenceSupport.resolvedBookmarkPath).first,
                  let path = saved.path, let bookmark = saved.bookmark,
                  let values = URL.resourceValues(forKeys: keys, fromBookmarkData: bookmark) else {
                suite.expect(false, "the saved file and bookmark survive the Shelf store round trip")
                return
            }
            let current = try target.resourceValues(forKeys: keys)
            suite.expect(values.creationDate != nil && values.creationDate == current.creationDate
                         && values.volumeUUIDString != nil && values.volumeUUIDString == current.volumeUUIDString
                         && (legacy || (values.fileIdentifier != nil && values.fileIdentifier == current.fileIdentifier)),
                         "a saved bookmark includes its volume and creation date, and new ones also include the file ID")
            Context.reset()
            let restored = Context.Service.Item(id: saved.id, payload: .file(URL(fileURLWithPath: path)),
                                                title: saved.title, icon: NSImage(), isImage: false, bookmark: bookmark)
            Context.Service.shared.items = [restored]
            let tile = Context.Tile(item: restored)
            click(tile, 1)
            click(tile, 2)
            finishClicks(suite)
            suite.expect(workspace.openedFile(target),
                         "a restored file or folder opens once (legacy \(legacy), rename \(rename))")
            suite.expect(workspace.openedURLs.first?.isFileReferenceURL() == true,
                         "a restored item reaches the workspace by reference (legacy \(legacy), rename \(rename))")
        }
        try check(folder, legacy: false)
        try check(document, legacy: false)
        let alias = root.appendingPathComponent("alias", isDirectory: true)
        try fm.createSymbolicLink(at: alias, withDestinationURL: folder)
        let viaAlias = alias.appendingPathComponent(document.lastPathComponent)
        suite.expect(viaAlias.path != document.path
                     && viaAlias.resolvingSymlinksInPath() == document.resolvingSymlinksInPath(),
                     "two temporary directory prefixes can lead to the same file")
        try check(viaAlias, legacy: false)
        try check(document, legacy: true)
        try check(document, legacy: true, rename: true)

        for bookmark in [nil, Data([1, 2, 3])] {
            Context.reset()
            let service = Context.Service.shared
            let entry = Context.Service.Item(payload: .file(folder), title: "Folder", icon: NSImage(),
                                              isImage: false, bookmark: bookmark)
            service.items = [entry]
            let tile = Context.Tile(item: entry)
            click(tile, 1)
            click(tile, 2)
            finishClicks(suite)
            suite.expect(workspace.openedURLs.isEmpty && service.removed.isEmpty && service.replacements.isEmpty,
                         "a missing or unreadable identity cannot open or retire the file")
            var shared: [URL] = []
            if let origin = ShelfActionOrigin(tile) {
                service.resolveActionFiles(.shareSheet, from: origin) { shared = $0 }
            }
            finishClicks(suite)
            suite.expect(shared == [folder], "sharing a live path still works without bookmark metadata")
        }
    }

    private static func drain(until done: () -> Bool) {
        let deadline = Date().addingTimeInterval(3)
        while !done() && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.005)) }
    }

    private static func beginAndWait(_ tile: Context.Tile) {
        tile.beginItemDrag(with: Context.NSEvent())
        drain { tile.pendingDragID == nil }
    }

    private enum PendingGesture: CaseIterable {
        case held, heldBatch, mouseUp, newSelection, restoredSelection, changedFile, renamedFile, changedChild
        case removed, detached
        case hiddenWindow, hiddenAncestor
    }

    private static func rebuildDuringDrag(_ suite: TestSuite, source: Context.Service.Item,
                                          sibling: Context.Service.Item) {
        let thumbnail = Context.Service.Item(id: sibling.id, payload: sibling.payload, title: sibling.title,
                                             icon: NSImage(size: NSSize(width: 21, height: 17)),
                                             isImage: sibling.isImage, hasContentThumbnail: true)
        let batchID = UUID()
        func batch(_ first: Context.Service.Item) -> Context.Service.Item {
            Context.Service.Item(id: batchID, payload: .batch([first, source]), title: "Files",
                                 icon: first.icon, isImage: false, hasContentThumbnail: first.hasContentThumbnail)
        }
        for gesture in PendingGesture.allCases {
            Context.reset()
            let service = Context.Service.shared
            let draggingBatch = gesture == .heldBatch || gesture == .changedChild
            service.items = draggingBatch ? [batch(sibling)] : [source, sibling]
            if gesture == .held { service.selection = [source.id] }
            let window = Context.window()
            let scroll = NSScrollView(frame: window.frame)
            let document = NSView()
            window.contentView = scroll
            scroll.documentView = document
            defer { window.contentView = nil }
            let coordinator = Context.ShelfTilesView.Coordinator()
            func rebuild() {
                Context.ShelfTilesView.rebuildTiles(scroll: scroll, items: service.items, selection: service.selection,
                                                    expandedBatches: [], pinnedIDs: [], coordinator: coordinator)
            }
            rebuild()
            guard let tile = document.subviews.first as? Context.Tile, tile.item.id == service.items[0].id else {
                suite.expect(false, "the Shelf rebuild mounts the source file tile")
                return
            }
            let held = DispatchSemaphore(value: 0)
            Context.Service.fileResolutionQueue.async { _ = held.wait(timeout: .now() + 3) }
            tile.mouseDragged(with: Context.NSEvent())
            suite.expect(tile.pendingDragID != nil && tile.sessionStarts == 0,
                         "the file gesture is pending when the sibling thumbnail arrives")
            // A completed thumbnail replaces the file and becomes its pile's face if it is first.
            let replacement = draggingBatch ? batch(thumbnail) : thumbnail
            service.items[draggingBatch ? 0 : 1] = replacement
            rebuild()
            let updated = document.subviews.compactMap { $0 as? Context.Tile }.first { $0.item.id == replacement.id }
            let showsThumbnail = updated?.subviews.flatMap(\.subviews).contains {
                ($0 as? NSImageView)?.image?.size == thumbnail.icon.size
            } ?? false
            suite.expect(showsThumbnail && updated?.item.hasContentThumbnail == true,
                         "the Shelf refreshes the thumbnail during file preparation for \(gesture)")
            switch gesture {
            case .held, .heldBatch: break
            case .mouseUp:
                tile.mouseUp(with: Context.NSEvent())
            case .newSelection:
                // SwiftUI has not redrawn yet, and the unselected source still resolves to the same drag leaves.
                service.selection = [sibling.id]
            case .restoredSelection:
                service.selection = [sibling.id]
                rebuild()
                service.selection = []
                rebuild()
            case .changedFile:
                service.items[0] = Context.Service.Item(id: source.id, payload: sibling.payload, title: sibling.title,
                                                        icon: source.icon, isImage: source.isImage)
                rebuild()
            case .renamedFile:
                let title = "Renamed file"
                service.items[0] = Context.Service.Item(id: source.id, payload: source.payload, title: title,
                                                        icon: source.icon, isImage: source.isImage)
                rebuild()
                let current = document.subviews.first as? Context.Tile
                let showsTitle = current?.subviews.contains { ($0 as? NSTextField)?.stringValue == title } ?? false
                suite.expect(tile.window == nil && current?.window === window && showsTitle,
                             "renaming a file detaches its old tooltip owner and mounts the new title")
            case .changedChild:
                // Stacking a note onto the first child preserves both its ID and the parent pile's face.
                let note = Context.dragItems([UUID()])[0]
                let nested = Context.Service.Item(id: thumbnail.id, payload: .batch([thumbnail, note]),
                                                  title: "2 items", icon: thumbnail.icon, isImage: false,
                                                  hasContentThumbnail: thumbnail.hasContentThumbnail)
                service.items[0] = batch(nested)
                rebuild()
                let current = document.subviews.first as? Context.Tile
                let child = current?.item.batchItems.first
                suite.expect(tile.window == nil && current?.window === window
                             && child?.id == nested.id && child?.batchItems.map(\.id) == [thumbnail.id, note.id],
                             "a changed child with the same ID detaches the pile's old tooltip owner")
            case .removed:
                service.items.removeFirst()
                rebuild()
            case .detached:
                window.contentView = nil
            case .hiddenWindow:
                window.shown = false // orderOut keeps the content attached to its window.
            case .hiddenAncestor:
                document.isHidden = true
            }
            held.signal()
            // A cancelled work item can skip its completion. Wait for every
            // earlier worker and its main-queue callback before testing either outcome.
            Context.Service.fileResolutionQueue.sync {}
            var delivered = false
            DispatchQueue.main.async { delivered = true }
            drain { delivered }
            suite.expect(delivered, "the pending file gesture finishes for \(gesture)")
            if gesture == .held || gesture == .heldBatch {
                let expected = gesture == .heldBatch ? [sibling, source] : [source]
                let urls = tile.draggingItems.compactMap { $0.item as? NSURL }.map { $0 as URL }
                suite.expect(tile.sessionStarts == 1 && service.activeInternalDragIDs == expected.map(\.id)
                             && urls.map(Context.Service.Item.Payload.file) == expected.map(\.payload),
                             "the held gesture starts once with its original files after the thumbnail rebuild")
                service.completeInternalDrag(dropAccepted: false)
            } else {
                suite.expect(tile.sessionStarts == 0 && service.activeInternalDragIDs.isEmpty,
                             "the pending gesture cannot start after \(gesture)")
            }
        }
    }

    private static func fileDragProtection(_ suite: TestSuite) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("vorss-shelf-drag-tests-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        do {
            let package = root.appendingPathComponent("Library.app", isDirectory: true)
            let resources = package.appendingPathComponent("Contents/Resources", isDirectory: true)
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)
            let inside = resources.appendingPathComponent("photo.jpeg")
            let plain = root.appendingPathComponent("plain.jpeg")
            try Data("package content".utf8).write(to: inside)
            try Data("ordinary file".utf8).write(to: plain)
            let directoryLink = root.appendingPathComponent("exports", isDirectory: true)
            let fileLink = root.appendingPathComponent("photo-link")
            let packageLink = root.appendingPathComponent("package-link")
            try fm.createSymbolicLink(at: directoryLink, withDestinationURL: resources)
            try fm.createSymbolicLink(at: fileLink, withDestinationURL: inside)
            try fm.createSymbolicLink(at: packageLink, withDestinationURL: package)

            func item(_ url: URL, bookmark: Data? = nil) -> Context.Service.Item {
                Context.Service.Item(payload: .file(url), title: url.lastPathComponent,
                                     icon: NSImage(), isImage: false, bookmark: bookmark)
            }
            rebuildDuringDrag(suite, source: item(plain), sibling: item(inside))
            // Hold the real preparation queue before the tile handles its event.
            // Main must be able to process cancellation before the I/O can start.
            Context.reset()
            let early = item(plain)
            let slowService = Context.Service.shared
            slowService.items = [early]
            let slowTile = Context.Tile(item: early)
            let releaseIO = DispatchSemaphore(value: 0)
            Context.Service.fileResolutionQueue.async { _ = releaseIO.wait(timeout: .now() + 3) }
            slowTile.beginItemDrag(with: Context.NSEvent())
            suite.expect(slowTile.pendingDragID != nil && slowTile.draggingItems.isEmpty
                         && slowService.activeInternalDragIDs.isEmpty,
                         "a delayed disk returns the mouse callback without taking the drag session")
            slowTile.cancelDragPreparation()
            releaseIO.signal()
            beginAndWait(slowTile)
            suite.expect(slowTile.draggedIDs == [early.id], "the next gesture can drag normally after cancellation")
            slowService.completeInternalDrag(dropAccepted: false)

            let held = DispatchSemaphore(value: 0)
            Context.Service.fileResolutionQueue.async { _ = held.wait(timeout: .now() + 3) }
            let released = Context.Tile(item: early)
            released.beginItemDrag(with: Context.NSEvent())
            Context.NSEvent.pressedMouseButtons = 0
            held.signal()
            drain { released.pendingDragID == nil }
            suite.expect(released.draggingItems.isEmpty && slowService.activeInternalDragIDs.isEmpty,
                         "a worker finishing after mouse-up cannot start a stale session")
            Context.reset()

            let cases: [(URL, Bool, String)] = [
                (inside, true, "package content"),
                (resources, true, "a directory inside a package"),
                (directoryLink.appendingPathComponent("photo.jpeg"), true, "content through a directory symlink"),
                (plain, false, "an ordinary file"),
                (package, false, "a whole package"),
                (fileLink, false, "a symlink to a package file"),
                (packageLink, false, "a symlink to a whole package"),
            ]
            for (url, protected, label) in cases {
                Context.reset()
                let service = Context.Service.shared
                let entry = item(url)
                service.items = [entry]
                let tile = Context.Tile(item: entry)
                beginAndWait(tile)
                let writer = tile.draggingItems.first?.item as? NSURL
                suite.expect(writer?.path == url.path && service.activeInternalDragIDs == [entry.id],
                       "the production tile keeps the selected payload and identity for \(label)")
                let operations = service.sourceOperationMask(for: .outsideApplication)
                suite.expect(operations == (protected ? .copy : [.copy, .move]),
                       "the production drag only protects package contents for \(label)")
                // Exercise a same-volume destination using only the offered
                // operation. Everything here belongs to this temporary fixture.
                let destination = root.appendingPathComponent("drop-\(UUID())")
                if operations.contains(.move) {
                    try fm.moveItem(at: url, to: destination)
                } else {
                    try fm.copyItem(at: url, to: destination)
                }
                suite.expect(fm.fileExists(atPath: destination.path)
                        && fm.fileExists(atPath: url.path) == protected,
                       "the offered transfer leaves package contents in place and permits legitimate moves for \(label)")
                if url == fileLink || url == packageLink {
                    suite.expect(fm.fileExists(atPath: inside.path),
                           "moving the symlink itself leaves its package target untouched")
                }
                if operations.contains(.move) {
                    try fm.moveItem(at: destination, to: url)
                } else {
                    try fm.removeItem(at: destination)
                }
                suite.expect(service.sourceOperationMask(for: .withinApplication) == .move,
                       "internal Shelf stacking remains a move for \(label)")
                service.completeInternalDrag(dropAccepted: false)
                suite.expect(!service.internalDragHoldsPackageContent && service.removed.isEmpty,
                       "cancelling \(label) clears the protection without removing its tile")
            }

            // The bookmark follows the inode into a package, but the stored
            // tile still has its old URL during the production drag callback.
            Context.reset()
            let recovered = resources.appendingPathComponent("recovered.jpeg")
            let saved = item(plain, bookmark: try plain.bookmarkData())
            try fm.moveItem(at: plain, to: recovered)
            let service = Context.Service.shared
            service.items = [saved]
            let healedTile = Context.Tile(item: saved)
            if let origin = ShelfActionOrigin(healedTile) {
                // A toolbar's original window becomes visible again before the disk
                // queue answers. Neither the old picker nor the old tools may open.
                let queueGate = DispatchSemaphore(value: 0)
                Context.Service.fileResolutionQueue.async { _ = queueGate.wait(timeout: .now() + 3) }
                var staleActions = 0
                service.resolveActionFiles(.shareSheet, from: origin) { _ in staleActions += 1 }
                service.resolveActionFiles(.mediaTools, from: origin) { _ in staleActions += 1 }
                Context.standaloneWindow.shelfPresentationID = UUID()
                guard let reopened = ShelfActionOrigin(healedTile) else {
                    suite.expect(false, "the reopened toolbar provides a new origin")
                    return
                }
                var freshURLs: [URL] = []
                service.resolveActionFiles(.shareSheet, from: reopened) { freshURLs = $0 }
                queueGate.signal()
                drain { service.pendingFileActions.count == 0 }
                suite.expect(staleActions == 0 && freshURLs.map(\.standardizedFileURL) == [recovered.standardizedFileURL],
                             "a reopened toolbar can share, while its earlier share and media requests expire")
                service.replacements.removeAll()
                var menuPresentations = 0
                service.resolveTileMenu(startingAt: saved, from: reopened, event: Context.NSEvent()) { files, _, _ in
                    menuPresentations += 1
                    suite.expect(files.urls.map(\.standardizedFileURL) == [recovered.standardizedFileURL]
                                 && files.currentReferences.first?.isFileReferenceURL() == true,
                                 "the menu receives the bookmarked file at its new location")
                    suite.expect(reopened.isCurrent && service.replacements.isEmpty,
                                 "the original menu anchor remains valid until presentation finishes")
                }
                drain { !service.replacements.isEmpty }
                suite.expect(menuPresentations == 1, "a single click on the renamed file presents one menu")
                // A bookmark resolves /var/folders through /private/var/folders.
                // Compare both URLs in their standardized form, just as for the drag below.
                if let replacement = service.replacements.first, case let .file(url) = replacement.payload {
                    suite.expect(service.replacements.count == 1 && replacement.id == saved.id
                                 && url.standardizedFileURL == recovered.standardizedFileURL,
                                 "after its menu, the same tile is healed to the renamed file exactly once")
                } else {
                    suite.expect(false, "the menu completion replaces the tile with its healed file")
                }
                service.replacements.removeAll()
            } else {
                suite.expect(false, "the renamed file has a menu anchor")
            }
            beginAndWait(healedTile)
            let writer = healedTile.draggingItems.first?.item as? NSURL
            suite.expect(writer.map { ($0 as URL).standardizedFileURL.path } == recovered.standardizedFileURL.path
                    && service.items.first?.payload == .file(plain)
                    && healedTile.replacementsAtStart == 0,
                   "the bookmark reaches the actual drag before the deferred saved-item replacement")
            suite.expect(service.sourceOperationMask(for: .outsideApplication) == .copy,
                   "a healed bookmark moved into a package cannot offer Finder a move")
            service.completeInternalDrag(dropAccepted: true)
            suite.expect(service.removed == [saved.id] && !service.internalDragHoldsPackageContent
                    && fm.fileExists(atPath: recovered.path),
                   "an accepted protected drag retires its tile and resets the drag state")

            Context.reset()
            let exported = root.appendingPathComponent("exported.jpeg")
            let savedInside = item(recovered, bookmark: try recovered.bookmarkData())
            try fm.moveItem(at: recovered, to: exported)
            let exportedService = Context.Service.shared
            exportedService.items = [savedInside]
            let exportedTile = Context.Tile(item: savedInside)
            beginAndWait(exportedTile)
            let exportedWriter = exportedTile.draggingItems.first?.item as? NSURL
            suite.expect(exportedWriter.map { ($0 as URL).standardizedFileURL.path } == exported.standardizedFileURL.path,
                   "a bookmark heals into the drag even outside its package")
            suite.expect(exportedService.sourceOperationMask(for: .outsideApplication) == [.copy, .move],
                   "a bookmark moved out of a package is checked at its new location and can move")
            exportedService.completeInternalDrag(dropAccepted: false)

            // Batch flattening and mixed selections use the same copy-only
            // decision, while pinned and retained files remain copy-only too.
            Context.reset()
            let note = Context.dragItems([UUID()])[0]
            let entry = item(inside)
            let batch = Context.Service.Item(payload: .batch([note, entry]), title: "batch",
                                            icon: NSImage(), isImage: false)
            let batchService = Context.Service.shared
            batchService.items = [batch]
            batchService.selection = [batch.id]
            let batchTile = Context.Tile(item: batch)
            beginAndWait(batchTile)
            suite.expect(batchTile.draggedIDs == [note.id, entry.id]
                    && batchService.sourceOperationMask(for: .outsideApplication) == .copy,
                   "a mixed batch protects its package content while retaining every leaf")
            batchService.completeInternalDrag(dropAccepted: false)
            // The earlier bookmark scenarios moved plain into and then out of
            // the package. Its current, ordinary path is exported.
            let ordinary = item(exported)
            let web = Context.Service.Item(payload: .link(URL(string: "https://example.com")!),
                                           title: "link", icon: NSImage(), isImage: false)
            batchService.items = [ordinary, note, web]
            batchService.selection = [ordinary.id, note.id, web.id]
            let ordinaryTile = Context.Tile(item: ordinary)
            beginAndWait(ordinaryTile)
            suite.expect(ordinaryTile.draggedIDs == [ordinary.id, note.id, web.id],
                         "a mixed drag preserves all three live items and their order")
            suite.expect(batchService.sourceOperationMask(for: .outsideApplication) == [.copy, .move],
                         "a text or link next to an ordinary file does not remove its move operation")
            batchService.completeInternalDrag(dropAccepted: false)

            let missing = item(root.appendingPathComponent("missing"))
            let offline = item(URL(fileURLWithPath: "/Volumes/VorssaintOffline-\(UUID())/offline"))
            batchService.items = [missing, offline]
            batchService.selection = [missing.id, offline.id]
            let missingTile = Context.Tile(item: missing)
            beginAndWait(missingTile)
            suite.expect(missingTile.draggingItems.isEmpty && batchService.removed.contains(missing.id)
                         && !batchService.removed.contains(offline.id),
                         "an all-missing grab retires only confirmed missing files on mounted volumes")
            let link = item(fileLink)
            batchService.beginInternalDrag(items: [link], from: Context.window(), containsPackageContent: false)
            suite.expect(batchService.sourceOperationMask(for: .outsideApplication) == [.copy, .move],
                   "a subsequent ordinary drag does not retain the previous package protection")
            batchService.pinnedIDs = [link.id]
            suite.expect(batchService.sourceOperationMask(for: .outsideApplication) == .copy,
                   "a pinned item remains copy-only")
            batchService.pinnedIDs = []
            Context.UserDefaults.standard.removeAfterDrop = false
            suite.expect(batchService.sourceOperationMask(for: .outsideApplication) == .copy,
                   "turning off removal keeps ordinary payloads copy-only")
            batchService.completeInternalDrag(dropAccepted: true)
        } catch {
            suite.expect(false, "shelf drag protection fixture failed: \(error)")
        }
    }
}
