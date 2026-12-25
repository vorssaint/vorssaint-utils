// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// A floating "shelf" that holds files, images, text and links you drop on it,
/// to drag back out into any app later. It's summoned at the cursor by a global
/// shortcut or, optionally, by shaking the mouse mid-drag. Items survive
/// relaunches (and updates): payloads persist in UserDefaults, and pasted
/// images and GIFs are stored next to the clipboard images in Application
/// Support.
///
/// No permissions required: the shortcut is a Carbon hot key, and the shake
/// detector is a passive global mouse monitor.
final class ShelfService: ObservableObject {
    static let shared = ShelfService()

    struct Item: Identifiable, Equatable {
        let id: UUID
        indirect enum Payload: Equatable {
            case file(URL)
            case text(String)
            case link(URL)
            case batch([Item])
        }
        let payload: Payload
        let title: String
        let icon: NSImage
        let isImage: Bool
        /// True once `icon` is a real decoded frame of the item's own
        /// content (an image thumbnail or a patched-in video frame), as
        /// opposed to a generic fallback icon. Purely a tile-sizing signal
        /// for ShelfTilesView: unlike `isImage`, it does not gate any
        /// decoding or kind-classification behavior.
        let hasContentThumbnail: Bool
        /// Finds a file payload again after a move or rename; nil for
        /// non-file payloads and for files whose bookmark could not be made.
        let bookmark: Data?

        init(id: UUID = UUID(), payload: Payload, title: String, icon: NSImage,
             isImage: Bool, hasContentThumbnail: Bool = false, bookmark: Data? = nil) {
            self.id = id
            self.payload = payload
            self.title = title
            self.icon = icon
            self.isImage = isImage
            self.hasContentThumbnail = hasContentThumbnail
            self.bookmark = bookmark
        }

        static func == (lhs: Item, rhs: Item) -> Bool { lhs.id == rhs.id }

        var fileCandidate: ShelfFileResolution.Candidate? {
            guard case let .file(url) = payload else { return nil }
            return .init(id: id, url: url, bookmark: bookmark)
        }

        var supportsQuickLook: Bool {
            guard let file = fileCandidate else { return false }
            return isImage || ShelfInteractionSupport.canPreviewFile(file.url)
        }

        /// Unlike `==`, which is id-only for selection and lookup purposes,
        /// this compares what actually determines a tile's appearance.
        /// Needed because replaceItem swaps in a same-id item with a
        /// healed URL/title after a moved or renamed file's bookmark
        /// resolves - an id-only comparison would call that unchanged.
        func hasSameContent(as other: Item, ignoringThumbnails: Bool = false) -> Bool {
            guard id == other.id, title == other.title, isImage == other.isImage,
                  ignoringThumbnails || (hasContentThumbnail == other.hasContentThumbnail && icon === other.icon)
            else { return false }
            switch (payload, other.payload) {
            case let (.file(lhs), .file(rhs)): return lhs == rhs && bookmark == other.bookmark
            case let (.text(lhs), .text(rhs)): return lhs == rhs
            case let (.link(lhs), .link(rhs)): return lhs == rhs
            case let (.batch(lhs), .batch(rhs)):
                return lhs.count == rhs.count && zip(lhs, rhs).allSatisfy {
                    $0.hasSameContent(as: $1, ignoringThumbnails: ignoringThumbnails)
                }
            default: return false
            }
        }

        var isBatch: Bool {
            if case .batch = payload { return true }
            return false
        }

        var batchItems: [Item] {
            if case let .batch(items) = payload { return items }
            return []
        }

        var leafCount: Int {
            switch payload {
            case .file, .text, .link: return 1
            case let .batch(items): return items.reduce(0) { $0 + $1.leafCount }
            }
        }

        /// This item flattened into the kinds ShelfTooltipSupport's pile
        /// breakdown needs, recursing the same way leafCount does so a pile
        /// containing another pile still counts every real leaf.
        var tooltipLeafKinds: [ShelfTooltipLeafKind] {
            switch payload {
            case .file: return [isImage ? .image : .file]
            case .text: return [.note]
            case .link: return [.link]
            case let .batch(items): return items.flatMap { $0.tooltipLeafKinds }
            }
        }

        /// Whether this item, or anything nested in it, is a file. Recurses
        /// the way leafCount does but stops at the first one it finds.
        var holdsFile: Bool {
            switch payload {
            case .file: return true
            case .text, .link: return false
            case let .batch(items): return items.contains(where: \.holdsFile)
            }
        }
    }

    @Published private(set) var items: [Item] = [] {
        didSet {
            if filesUndo != nil, !sameFiles(as: oldValue) { filesUndo = nil }
            contentRevision &+= 1
            scheduleRefit()
            schedulePersist()
            // An explicit open lasts until the next edit. Removing the final
            // item can still leave the card open for Undo.
            if items.isEmpty { dockedForcedOpen = false }
            scheduleDockedSync()
        }
    }
    /// Ids of tiles the user has selected; a drag of any selected tile drags
    /// the whole selection out together.
    @Published private(set) var selection: Set<UUID> = []
    /// Last tile explicitly touched, used as the start of a Shift-click range.
    private var selectionAnchor: UUID?
    @Published private(set) var expandedBatches: Set<UUID> = []
    /// Items the user pinned: they stay after a drag-out and a Clear all, so
    /// files reused across sessions do not have to be shelved again. Saved
    /// with the items; a pinned pile protects everything inside it.
    @Published private(set) var pinnedIDs: Set<UUID> = [] {
        didSet { schedulePersist() }
    }
    /// The item most recently put on the shelf, so the tiles can scroll it
    /// into view. Not persisted: it means "just now", and a relaunch has no
    /// just now.
    @Published private var lastAddedID: UUID?
    /// Counts every mutation of `items`, including one that swaps an item for
    /// a same-id replacement. `Item.==` is id-only by design, so a SwiftUI
    /// view taking `[Item]` alone compares equal after such a swap and its
    /// `updateNSView` is never called: an async-patched video thumbnail would
    /// sit in `items` and never reach the screen. Feeding this to the tiles
    /// gives them a value that always differs, so the redraw is decided by
    /// `rebuildTiles`' own content check rather than by id equality.
    @Published private(set) var contentRevision = 0
    /// Counts adds so the tiles can tell a genuine arrival from a redraw.
    /// The resolved reveal target is not enough on its own: it changes when a
    /// pile is expanded, and it repeats when two files land in the same pile.
    @Published private(set) var addSerial = 0
    /// Pinning is intentionally session-only: it means "keep this open while
    /// I work", not "reopen a floating panel on every launch".
    @Published private(set) var isPinned = false
    @Published private(set) var automaticExclusions: [String] = []

    private var panel: NSPanel?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var registeredShortcut: GlobalShortcut?
    private var mouseMonitor: Any?
    private var shakeSamples: [(t: TimeInterval, x: CGFloat)] = []
    private var lastSummon: TimeInterval = 0
    /// Screen frame of the app's menu bar icon, set by the AppDelegate. The
    /// docked shelf hangs right under it, so this service can anchor there
    /// without reaching into the app layer. It lives on the type, not the
    /// instance: launch registers the anchor whether or not the shelf is
    /// installed, and assigning it must not bring this service — its saved
    /// items and their restore — to life for someone who has no shelf.
    static var statusItemFrameProvider: (() -> NSRect?)?
    /// The shelf docked under the menu bar icon (the "keep it in the menu bar"
    /// option). It stays put while the shelf has items and only shrinks to a
    /// pill or grows back to the full card in place, never a second window and
    /// never a new menu bar icon.
    private var dockedPanel: NSPanel?
    static let willHidePanel = Notification.Name("ShelfService.willHidePanel")
    var standalonePanel: NSPanel? { isVisible ? panel : dockedPanel }
    @Published private(set) var dockedReveal: EdgePeekReveal?
    private var dockedTransition: DispatchWorkItem?
    private var pillReturn: DispatchWorkItem?
    private var pillExitMonitor: Any?
    @Published private(set) var pillTucked = false
    private var pillHovered = false
    private var movingPill = false
    /// Collapsed means the small pill; expanded means the full card. A drag in
    /// flight forces it open so there is a real target to drop onto.
    @Published private(set) var dockedCollapsed = true {
        didSet {
            if dockedCollapsed && !oldValue { (dockedPanel as? KeyableShelfPanel)?.retireFileActions() }
        }
    }
    @Published private(set) var dockedDragActive = false
    /// During a drag the card only opens once the pointer comes near; far away
    /// it stays a pill, so a drag across the screen never throws a big box open.
    @Published private(set) var dockedProximate = false
    /// Mirrors `ShelfDockPlacement.current()` so the pill redraws as the badge.
    @Published private(set) var dockedPlacement = ShelfDockPlacement.menuBar
    /// A brief green tick after a drop lands, shown on the pill.
    @Published private(set) var dockedJustCaught = false
    private var dockedFlashWork: DispatchWorkItem?
    private var dockedEndWork: DispatchWorkItem?
    private var dockDwellStart: TimeInterval?
    /// The global monitor cannot see every way a drag ends (drops on our own
    /// windows, cancelled drags, mouse-ups the drag machinery consumes), so a
    /// small timer watches the physical button and advances hover dwells after
    /// pointer movement stops. Alive only during a drag.
    private var dockedWatchdog: Timer?
    /// Set when the shortcut or a menu opens an empty shelf on purpose, so it
    /// shows even with nothing in it yet. Items keep it up on their own.
    private var dockedForcedOpen = false
    private let autoHideDelay: TimeInterval = 5
    private let autoHideFadeDuration: TimeInterval = 0.22
    private var autoHideTimer: Timer?
    private var autoHideFadeTimer: Timer?
    private var autoHideFadeStart: Date?
    private var pointerInsidePanel = false
    @Published private(set) var dropTargeted = false
    @Published private(set) var hotkeyRegistrationFailed = false
    private var shortcutSelectionRequests = ShelfShortcutSelectionRequests()
    private var interactionDepth = 0
    /// Drag-pasteboard change count captured when the current gesture started.
    /// Finder bumps the count after this point. The drag pasteboard retains
    /// the previous drag's items indefinitely, so only a bump during the
    /// current gesture may read as content being dragged.
    private var dragBaselineChangeCount = 0
    /// Drag-pasteboard change count when the previous gesture ended, which is
    /// where a gesture in the Dock counts from: a Dock stack can publish its
    /// drag before the mouse-down reaches the monitor.
    private var dragRestingChangeCount = 0
    /// Whether the current gesture's start was observed. macOS 27 moves
    /// windows in the window server, and the title-bar mouse-down (sometimes
    /// the mouse-up too) never reaches global monitors while the dragged
    /// events still do. A gesture with an unseen start re-baselines on its
    /// first dragged event, so a stale baseline cannot misread a window move
    /// as a content drag (issue #240).
    private var dragGesture = ShelfDragGesture.idle
    private var dragBeganInDock = false
    private var dockStackCandidate = false
    private var dragSourceBundleIdentifier: String?
    private var activeInternalDragIDs: [UUID] = []
    private var internalDragHoldsPackageContent = false
    private weak var internalDragWindow: NSWindow?
    private var internalDragWasMerged = false
    /// The edge (and screen) a drag is currently dwelling near, before it has
    /// dwelled long enough to trigger a peek. Reset whenever the pointer
    /// leaves every edge's hot zone, so a fresh dwell always starts from
    /// zero. Keeping the whole match, not just the edge, matters on a
    /// vertically stacked multi-monitor setup: two screens can both have a
    /// left edge, and crossing from one to the other should restart the
    /// dwell rather than carry it over.
    private var edgeDwellMatch: ShelfEdgeMatch?
    private var edgeDwellStart: TimeInterval?
    /// Set while the panel is showing because of an edge-drag peek, so its
    /// own retreat rule can be told apart from an ordinary shake/shortcut
    /// opening (which uses the ordinary idle-timer auto-hide instead).
    private var edgePeekMatch: ShelfEdgeMatch?
    private var edgePeekEndWork: DispatchWorkItem?
    private var edgePeekOpenWork: DispatchWorkItem?
    private var edgePeekRetractWork: DispatchWorkItem?
    @Published private(set) var edgePeekReveal: EdgePeekReveal?
    private var promiseTransfers: [UUID: (target: UUID?, transfer: ShelfFilePromiseTransfer, additions: [Item])] = [:]

    struct EdgePeekReveal: Equatable {
        let origin: UnitPoint
        var isExpanded: Bool
    }

    private let tempDir: URL = {
        let id = Bundle.main.bundleIdentifier ?? "com.vorssaint.utils"
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VorssaintShelf", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Payload files for pasted images and GIFs, next to the clipboard images:
    /// Application Support/<bundle id>/ShelfFiles. They used to live in the
    /// system temp dir, but persistent items cannot (the OS, or our own
    /// startup sweep, could delete them at any point).
    private static let storeDirectory: URL? = PrivateFileStore.containerURL?
        .appendingPathComponent("ShelfFiles", isDirectory: true)

    /// Writes coalesce per mutation cycle already; the JSON encode itself
    /// also stays off the main thread (a full shelf of large texts is real
    /// work), serialized so blobs land in mutation order.
    private static let persistQueue = DispatchQueue(label: "com.vorssaint.utils.shelf-persist",
                                                    qos: .utility)

    // File providers may block for seconds. Keep all drag metadata reads off
    // the main thread and bound the number of outstanding reads on slow volumes.
    /// The single queue every shelf file check runs on: drag preparation and
    /// the Open/Reveal/Share actions share it, off the main thread.
    private static let fileResolutionQueue = DispatchQueue(label: "com.vorssaint.utils.shelf-file-resolution",
                                                           qos: .userInitiated)

    /// The Open With rows of a tile menu ask Launch Services about every file
    /// and read each application's name from disk; that work runs here, off
    /// the main thread, before the menu is built.
    private static let menuPreparationQueue = DispatchQueue(label: "com.vorssaint.utils.shelf-menu-preparation",
                                                            qos: .userInitiated)

    private var persistScheduled = false
    /// Gates persistence until the restore has landed, so an early mutation
    /// cannot overwrite the saved shelf with a partial list.
    private var restoreCompleted = false

    private init() {
        automaticExclusions = Defaults.sanitizedBundleIdentifierList(
            UserDefaults.standard.stringArray(forKey: DefaultsKey.shelfAutomaticExclusions) ?? [])
        restoreItems()
    }

    var isVisible: Bool { panel?.isVisible == true }
    var itemCount: Int { items.reduce(0) { $0 + $1.leafCount } }
    var visibleItems: [Item] { visibleItems(in: items) }

    /// The tile the view should scroll into view, or nil when there is
    /// nothing to reveal. Resolved here because only the service knows the
    /// item tree and which piles are expanded.
    var revealTargetID: UUID? {
        guard let lastAddedID else { return nil }
        return ShelfRevealSupport.visibleAncestorID(of: lastAddedID,
                                                    in: revealNodes(for: items),
                                                    expanded: expandedBatches)
    }

    private func revealNodes(for items: [Item]) -> [ShelfRevealNode] {
        items.map { item in
            guard case let .batch(children) = item.payload else {
                return ShelfRevealNode(id: item.id)
            }
            return ShelfRevealNode(id: item.id, children: revealNodes(for: children))
        }
    }

    static let tileDropTypes: [NSPasteboard.PasteboardType] = {
        var types: [NSPasteboard.PasteboardType] = [
            .fileURL,
            .URL,
            .string,
            .tiff,
            .png,
            NSPasteboard.PasteboardType(UTType.gif.identifier),
            NSPasteboard.PasteboardType("NSFilenamesPboardType"),
            NSPasteboard.PasteboardType("NSURLPboardType"),
            NSPasteboard.PasteboardType(UTType.fileURL.identifier),
            NSPasteboard.PasteboardType(UTType.image.identifier),
            NSPasteboard.PasteboardType(UTType.url.identifier),
            NSPasteboard.PasteboardType(UTType.text.identifier),
            NSPasteboard.PasteboardType(UTType.plainText.identifier),
            // File promises are received only after the drop is accepted.
            NSPasteboard.PasteboardType("Apple files promise pasteboard type"),
            NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-url"),
            NSPasteboard.PasteboardType("com.apple.pasteboard.promised-file-content-type"),
        ]
        types.append(contentsOf: NSFilePromiseReceiver.readableDraggedTypes.map {
            NSPasteboard.PasteboardType($0)
        })
        return types
    }()

    // MARK: - Lifecycle

    func syncWithPreferences() {
        reloadAutomaticExclusions()
        if NotchSupport.routesShelf() { hide(); hideDocked(); retractEdgePeek() }
        if AppFeature.shelf.isAvailable, UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled) {
            syncHotkey()
            syncDragMonitor()
        } else {
            shortcutSelectionRequests.invalidate()
            cancelPendingPromiseDeliveries()
            unregisterHotkey()
            stopDragMonitor()
            hide()
            hideDocked()
        }
        syncDockedShelf()
    }

    func addAutomaticExclusion(_ bundleIdentifier: String) {
        let updated = Defaults.sanitizedBundleIdentifierList(automaticExclusions + [bundleIdentifier])
        guard updated != automaticExclusions else { return }
        automaticExclusions = updated
        UserDefaults.standard.set(updated, forKey: DefaultsKey.shelfAutomaticExclusions)
    }

    func removeAutomaticExclusion(_ bundleIdentifier: String) {
        let updated = automaticExclusions.filter { $0 != bundleIdentifier }
        guard updated != automaticExclusions else { return }
        automaticExclusions = updated
        UserDefaults.standard.set(updated, forKey: DefaultsKey.shelfAutomaticExclusions)
    }

    private func reloadAutomaticExclusions() {
        let stored = UserDefaults.standard.stringArray(forKey: DefaultsKey.shelfAutomaticExclusions) ?? []
        let sanitized = Defaults.sanitizedBundleIdentifierList(stored)
        if stored != sanitized {
            UserDefaults.standard.set(sanitized, forKey: DefaultsKey.shelfAutomaticExclusions)
        }
        if automaticExclusions != sanitized { automaticExclusions = sanitized }
    }

    /// Re-reads the sub-preferences that need the global drag monitor (shake or
    /// Shift to open and the docked shelf); the monitor lives only while the
    /// shelf is on and at least one of them wants it.
    func syncDragMonitor() {
        let defaults = UserDefaults.standard
        let wanted = defaults.bool(forKey: DefaultsKey.shelfEnabled)
            && (defaults.bool(forKey: DefaultsKey.shelfShakeToOpen)
                || defaults.bool(forKey: DefaultsKey.shelfShiftToOpen)
                || defaults.bool(forKey: DefaultsKey.shelfDropZoneEnabled)
                || defaults.bool(forKey: DefaultsKey.shelfEdgeDragEnabled)
                || NotchSupport.revealsShelfDrag())
        if wanted { startDragMonitor() } else { stopDragMonitor() }
        syncDockedShelf()
    }

    // MARK: - Triggers

    func syncHotkey() {
        let wanted = UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled)
            && UserDefaults.standard.bool(forKey: DefaultsKey.shelfShortcutEnabled)
        if wanted { registerHotkey() } else { unregisterHotkey() }
    }

    private func registerHotkey() {
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.shelfShortcut,
                                            fallback: .shelfDefault)
        if hotKeyRef != nil, registeredShortcut == shortcut { return }
        unregisterHotkey()
        if hotKeyHandler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, event, userData -> OSStatus in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                var id = EventHotKeyID()
                if let event {
                    GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                      EventParamType(typeEventHotKeyID), nil,
                                      MemoryLayout<EventHotKeyID>.size, nil, &id)
                }
                // Not our hotkey: hand it back so the keep-awake handler on the
                // same dispatch target still receives its shortcut. Returning noErr
                // would swallow it.
                guard id.signature == 0x5655_5348, id.id == 2
                else { return OSStatus(eventNotHandledErr) }
                let service = Unmanaged<ShelfService>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { service.handleShortcut() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
        }
        let id = EventHotKeyID(signature: 0x5655_5348, id: 2) // 'VUSH'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.carbonKeyCode,
                                         shortcut.carbonModifiers,
                                         id, GetEventDispatcherTarget(), 0, &ref)
        if status == noErr, let ref {
            hotKeyRef = ref
            registeredShortcut = shortcut
            hotkeyRegistrationFailed = false
            SystemShortcutTakeover.claim(DefaultsKey.shelfShortcut, shortcut: shortcut)
        } else {
            hotKeyRef = nil
            registeredShortcut = nil
            hotkeyRegistrationFailed = true
        }
    }

    /// Lets go of the global key while a shortcut field is listening, so the
    /// user can record the very combination this feature uses. The next
    /// `syncWithPreferences` takes it back.
    func suspendShortcut() { unregisterHotkey() }

    private func unregisterHotkey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            SystemShortcutTakeover.release(DefaultsKey.shelfShortcut)
        }
        hotKeyRef = nil
        registeredShortcut = nil
        hotkeyRegistrationFailed = false
    }

    private func startDragMonitor() {
        guard mouseMonitor == nil else { return }
        closeDragGesture()
        dragBeganInDock = false
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self else { return }
            switch event.type {
            case .leftMouseDown:
                self.beginDragGesture(with: event)
                self.shakeSamples.removeAll()
            case .leftMouseUp:
                self.closeDragGesture()
                self.endDockedDrag()
                self.endEdgePeekDrag()
            default:
                if self.dragGesture == .idle {
                    self.beginDragGesture(with: event)
                }
                self.dragBeganInDock = self.dragBeganInDock || self.eventBelongsToDock(event)
                if NotchSupport.routesShelf() {
                    if self.automaticOpenAllowed, self.isContentDragActive() {
                        NotchService.shared.fileDragChanged(true)
                    }
                    self.startDockedWatchdog()
                    return
                }
                let defaults = UserDefaults.standard
                if defaults.bool(forKey: DefaultsKey.shelfShakeToOpen) {
                    self.handleDrag(event)
                }
                if defaults.bool(forKey: DefaultsKey.shelfShiftToOpen) {
                    self.handleShiftDrag(event)
                }
                if defaults.bool(forKey: DefaultsKey.shelfDropZoneEnabled) {
                    self.handleDragForDock(event)
                }
                if defaults.bool(forKey: DefaultsKey.shelfEdgeDragEnabled) {
                    self.handleDragForEdge(at: event.timestamp)
                }
                // Every open gesture gets the button watchdog, not just one
                // that engaged the drop zone: a mouse-up swallowed by the
                // drag machinery or one of our own windows would otherwise
                // leave the gesture open with a stale baseline, and the next
                // orphan window-move drag would read as fresh content.
                self.startDockedWatchdog()
            }
        }
    }

    private func stopDragMonitor() {
        dockStackCandidate = false
        NotchService.shared.fileDragChanged(false)
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        shakeSamples.removeAll()
        dragGesture = .idle
        dragSourceBundleIdentifier = nil
        dockedWatchdog?.invalidate()
        dockedWatchdog = nil
        dockedEndWork?.cancel()
        dockedEndWork = nil
        dockDwellStart = nil
        dockedDragActive = false
        dockedProximate = false
        edgeDwellMatch = nil
        edgeDwellStart = nil
        retractEdgePeek()
    }

    /// Detects a back-and-forth shake of the pointer during a drag: enough
    /// horizontal direction reversals and travel in a short window.
    private func handleDrag(_ event: NSEvent) {
        let t = event.timestamp
        shakeSamples.append((t, NSEvent.mouseLocation.x))
        shakeSamples.removeAll { t - $0.t > 0.5 }
        guard shakeSamples.count >= 5 else { return }

        var reversals = 0
        var travel: CGFloat = 0
        var lastDirection = 0
        for i in 1..<shakeSamples.count {
            let dx = shakeSamples[i].x - shakeSamples[i - 1].x
            travel += abs(dx)
            let direction = dx > 6 ? 1 : (dx < -6 ? -1 : 0)
            if direction != 0 {
                if lastDirection != 0, direction != lastDirection { reversals += 1 }
                lastDirection = direction
            }
        }
        if reversals >= 3, travel > 220, t - lastSummon > 1.0 {
            // Only when content is actually being dragged — not when a window is
            // being moved (nothing droppable, so the shelf shouldn't appear).
            guard isContentDragActive() else { return }
            guard automaticOpenAllowed else { return }
            lastSummon = t
            shakeSamples.removeAll()
            DispatchQueue.main.async { [weak self] in self?.summon() }
        }
    }

    /// Opens the shelf at the cursor when Shift goes down during a content
    /// drag, the same summon as the shake without the gesture. Mouse events
    /// carry the modifier state, so this needs no keyboard monitoring; with
    /// the pointer perfectly still it waits for the next drag event.
    private func handleShiftDrag(_ event: NSEvent) {
        let opens = dragGesture.shouldOpenWithShift(shiftDown: event.modifierFlags.contains(.shift)) {
            isContentDragActive() && automaticOpenAllowed
        }
        guard opens else { return }
        lastSummon = event.timestamp
        shakeSamples.removeAll()
        DispatchQueue.main.async { [weak self] in self?.summon() }
    }

    private func isContentDragActive() -> Bool {
        let pasteboard = NSPasteboard(name: .drag)
        return ShelfInteractionSupport.isContentDrag(
            gestureChangeCount: dragBaselineChangeCount,
            restingChangeCount: dragRestingChangeCount,
            changeCount: pasteboard.changeCount,
            beganInDock: dragBeganInDock,
            hasDroppableContent: { pasteboardHasDroppableContent(pasteboard) })
    }

    /// Opens a gesture at its first observed event: the mouse-down when it
    /// reaches the global monitor, or the first dragged event when the window
    /// server consumed the down (window moves on macOS 27).
    private func beginDragGesture(with event: NSEvent) {
        dragGesture = .tracking
        dragBaselineChangeCount = NSPasteboard(name: .drag).changeCount
        dragBeganInDock = eventBelongsToDock(event)
        // Require the original press above the Dock. An orphaned drag event
        // or a tile picked up on the bar must not qualify as a stack item.
        dockStackCandidate = dragBeganInDock && event.type == .leftMouseDown
            && NSScreen.pointerVisibleFrame.contains(NSEvent.mouseLocation)
        dragSourceBundleIdentifier = sourceBundleIdentifier(for: event)
    }

    /// Closes the gesture and absorbs whatever a finished drag left retained
    /// on the drag pasteboard, so a later gesture with an unseen start cannot
    /// mistake it for fresh content.
    private func closeDragGesture() {
        dockStackCandidate = false
        edgeDwellStart = nil
        edgeDwellMatch = nil
        if !isInternalDragActive { NotchService.shared.fileDragChanged(false) }
        dragGesture = .idle
        dragBaselineChangeCount = NSPasteboard(name: .drag).changeCount
        dragRestingChangeCount = dragBaselineChangeCount
    }

    /// A drag from one of our own windows never reaches the global monitor,
    /// so no gesture closes after it. What it left on the drag pasteboard is
    /// absorbed here, or the next press in the Dock would count it (#2212).
    func absorbOwnDrag() {
        dragRestingChangeCount = NSPasteboard(name: .drag).changeCount
    }

    private func pasteboardHasDroppableContent(_ pasteboard: NSPasteboard) -> Bool {
        (pasteboard.types ?? []).contains {
            ShelfPasteboardSupport.isDroppablePasteboardType($0.rawValue)
        }
    }

    private func eventBelongsToDock(_ event: NSEvent) -> Bool {
        if let cgEvent = event.cgEvent {
            let pid = pid_t(cgEvent.getIntegerValueField(.eventSourceUnixProcessID))
            if isDockProcess(pid) { return true }
        }

        guard event.windowNumber > 0 else { return false }
        guard let infos = CGWindowListCopyWindowInfo(.optionIncludingWindow,
                                                     CGWindowID(event.windowNumber)) as? [[String: Any]],
              let info = infos.first else { return false }
        if let pidNumber = info[kCGWindowOwnerPID as String] as? NSNumber,
           isDockProcess(pid_t(pidNumber.int32Value)) {
            return true
        }
        return (info[kCGWindowOwnerName as String] as? String) == "Dock"
    }

    private func isDockProcess(_ pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock"
    }

    private var automaticOpenAllowed: Bool {
        ShelfInteractionSupport.allowsAutomaticOpen(
            sourceBundleIdentifier: dragSourceBundleIdentifier,
            excludedBundleIdentifiers: Set(automaticExclusions))
    }

    /// Global NSEvents sometimes expose the owning window directly and
    /// sometimes only the foreground app. Prefer the concrete event owner,
    /// then fall back to the foreground process so Finder and browsers remain
    /// classifiable without Screen Recording.
    private func sourceBundleIdentifier(for event: NSEvent) -> String? {
        if event.windowNumber > 0,
           let infos = CGWindowListCopyWindowInfo(.optionIncludingWindow,
                                                  CGWindowID(event.windowNumber)) as? [[String: Any]],
           let pidNumber = infos.first?[kCGWindowOwnerPID as String] as? NSNumber,
           let bundleID = NSRunningApplication(processIdentifier: pid_t(pidNumber.int32Value))?.bundleIdentifier {
            return bundleID
        }
        if dragBeganInDock { return "com.apple.dock" }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    // MARK: - Docked shelf (under the menu bar icon)

    /// True while the docked shelf should show its full card rather than the
    /// collapsed pill: either the user expanded it, or a drag needs a real
    /// target to aim at.
    /// Whether to show the full card rather than the pill. During a drag it is
    /// governed by pointer proximity; otherwise by the user's own collapse.
    var dockedExpanded: Bool {
        dockedDragActive ? dockedProximate : !dockedCollapsed
    }
    var dockedVisible: Bool { dockedPanel?.isVisible == true }

    private var dockedFeatureOn: Bool {
        !NotchSupport.routesShelf() && AppFeature.shelf.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled)
            && UserDefaults.standard.bool(forKey: DefaultsKey.shelfDropZoneEnabled)
    }

    private var edgeFeatureOn: Bool {
        !NotchSupport.routesShelf() && AppFeature.shelf.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled)
            && UserDefaults.standard.bool(forKey: DefaultsKey.shelfEdgeDragEnabled)
    }

    /// A qualifying drag is in flight: keep the pill under the icon as a small,
    /// minimized target, and let the card open only when the pointer dwells near
    /// it. It never hides mid drag on its own account. If the classic shelf
    /// panel comes up instead (shake, shortcut, or now an edge peek), that
    /// panel is the target and `syncDockedShelf` steps the docked one aside
    /// for as long as the classic panel is visible, one shelf at a time.
    private func handleDragForDock(_ event: NSEvent) {
        guard dockedFeatureOn, automaticOpenAllowed, !isVisible,
              !isInternalDragActive, isContentDragActive() else { return }
        // Drag events still flowing means the drag is alive: a pending end
        // (queued by a mouse-up that turned out to start a new drag) is stale.
        dockedEndWork?.cancel()
        dockedEndWork = nil
        var changed = false
        if !dockedDragActive { dockedDragActive = true; changed = true }
        if updateDockedProximity(at: event.timestamp) { changed = true }

        startDockedWatchdog()
        if changed { scheduleDockedSync() }
    }

    /// Advances the hover dwell from both drag events and the drag watchdog.
    /// A user can stop moving immediately after entering the pill, so relying
    /// on another dragged event would leave the 150 ms dwell unfinished.
    private func updateDockedProximity(at now: TimeInterval) -> Bool {
        var changed = false
        let mouse = NSEvent.mouseLocation
        // Joining a moved pill to the status item would create a giant
        // rectangular trigger across the desktop.
        let attached = dockedPlacement == .menuBar && storedPill == nil
        let near = ShelfDockDragSupport.isPointNearDock(
            point: mouse,
            isProximate: dockedProximate,
            panelFrame: dockedPanel?.frame,
            anchorFrame: attached ? Self.statusItemFrameProvider?() : nil,
            screenFrame: dockedPanel?.screen?.frame)

        if dockedProximate {
            if !near {
                dockedProximate = false
                dockDwellStart = nil
                changed = true
            }
        } else {
            if near {
                if dockDwellStart == nil {
                    dockDwellStart = now
                }
                if let start = dockDwellStart, ShelfDockDragSupport.hasDwelled(since: start, now: now) {
                    dockedProximate = true
                    changed = true
                }
            } else {
                dockDwellStart = nil
            }
        }
        return changed
    }

    /// The drag ended. Drop the drag state; if a drop landed the shelf now has
    /// items and settles to a pill, otherwise it goes away. The short delay
    /// lets a drop that is still landing on the card claim it first; scheduled
    /// as a single cancellable work item so the monitor and the watchdog can
    /// both call this without racing each other.
    private func endDockedDrag() {
        dockDwellStart = nil
        guard dockedDragActive, dockedEndWork == nil else { return }
        dockedWatchdog?.invalidate()
        dockedWatchdog = nil
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.dockedEndWork = nil
            self.dockedTransition?.cancel()
            self.dockedTransition = nil
            self.dockedReveal = nil
            self.dockedDragActive = false
            self.dockedProximate = false
            // A drop keeps the tick pill; a miss just collapses.
            if !self.dockedJustCaught { self.dockedCollapsed = true }
            self.syncDockedShelf()
        }
        dockedEndWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// Ends the drag state even when no mouse-up ever reaches the global
    /// monitor: the drag machinery can consume it, the drop may land on one of
    /// our own windows, or the drag may be cancelled. The physical button is
    /// the one truth that survives all of those. The same tick also completes
    /// a dock or edge dwell after the pointer comes to rest.
    private func startDockedWatchdog() {
        guard dockedWatchdog == nil else { return }
        // A stationary pointer at the edge needs another sample near the dwell deadline.
        let interval = edgeFeatureOn ? 0.05 : ShelfDockDragSupport.dwell
        dockedWatchdog = Timer.scheduledTimer(
            withTimeInterval: interval,
            repeats: true
        ) { [weak self] _ in
            guard let self else { return }
            guard self.dockedDragActive || self.dragGesture != .idle else {
                self.dockedWatchdog?.invalidate()
                self.dockedWatchdog = nil
                return
            }
            guard CGEventSource.buttonState(.combinedSessionState, button: .left) else {
                self.closeDragGesture()
                self.endDockedDrag()
                self.endEdgePeekDrag()
                return
            }
            let now = ProcessInfo.processInfo.systemUptime
            if self.dockedDragActive, self.updateDockedProximity(at: now) {
                self.scheduleDockedSync()
            }
            self.handleDragForEdge(at: now)
        }
        dockedWatchdog?.tolerance = interval / 5
    }

    /// Keep the revealed card open while the user aims for a tile.
    private func handleDragForEdge(at now: TimeInterval) {
        guard edgeFeatureOn, automaticOpenAllowed, !isInternalDragActive,
              dockStackCandidate || isContentDragActive() else { return }
        let mouse = NSEvent.mouseLocation
        if let edgePeekMatch {
            if let panel, panel.frame.insetBy(dx: -20, dy: -20).contains(mouse) { return }
            guard !ShelfEdgeDragSupport.stillNear(edgePeekMatch, point: mouse,
                                                  distance: ShelfEdgeDragSupport.retreatDistance)
            else { return }
            retractEdgePeek()
            return
        }
        // The capsule owns a drop aimed directly at it, even at the edge.
        guard !isVisible, !dockedProximate, dockDwellStart == nil else {
            edgeDwellMatch = nil
            edgeDwellStart = nil
            return
        }
        let screens = NSScreen.screens.map { ShelfEdgeScreen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        guard let matched = ShelfEdgeDragSupport.match(at: mouse, screens: screens,
                                                       distance: ShelfEdgeDragSupport.triggerDistance)
        else {
            edgeDwellMatch = nil
            edgeDwellStart = nil
            return
        }
        if edgeDwellMatch != matched {
            edgeDwellMatch = matched
            edgeDwellStart = now
        }
        guard let edgeDwellStart, ShelfEdgeDragSupport.hasDwelled(since: edgeDwellStart, now: now)
        else { return }
        // Consult window metadata only after a full edge dwell, never on
        // every mouse movement. Do not trust stale global pasteboard data.
        if dockStackCandidate, !isContentDragActive(),
           !ShelfEdgeDragSupport.hasDockStackDrag(in: NotchAppFullscreen.onScreenWindows() ?? [],
                                                   isDock: isDockProcess) {
            self.edgeDwellStart = now
            return
        }
        summonEdgePeek(matched, mouse: mouse)
    }

    private func summonEdgePeek(_ match: ShelfEdgeMatch, mouse: CGPoint) {
        guard AppFeature.shelf.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled) else { return }
        cancelEdgePeekWork()
        edgePeekMatch = match
        edgeDwellMatch = nil
        edgeDwellStart = nil
        let panel = ensurePanel()
        cancelAutoHide()
        let view = panel.contentViewController!.view
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        let visible = visibleFrame(for: match.screen)
        panel.setFrame(ShelfEdgeDragSupport.panelFrame(size: size, visible: visible,
                                                        mouseY: mouse.y, edge: match.edge),
                       display: true)
        let y = (panel.frame.maxY - mouse.y) / max(1, panel.frame.height)
        let origin = UnitPoint(x: match.edge == .left ? 0 : 1, y: min(1, max(0, y)))
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        edgePeekReveal = EdgePeekReveal(origin: origin, isExpanded: reduceMotion)
        // Keep the first presented frame collapsed. The next run-loop turn
        // expands it only after SwiftUI has laid out the card, so the full
        // panel never flashes before its edge reveal begins.
        // Do not let AppKit add its own zoom on top of the card's spring.
        panel.animationBehavior = .none
        panel.alphaValue = reduceMotion ? 1 : 0
        panel.orderFrontRegardless()
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        updatePointerInsidePanel()
        scheduleDockedSync()
        guard !reduceMotion else { return }
        let work = DispatchWorkItem { [weak self, weak panel] in
            guard let self, let panel,
                  self.edgePeekMatch == match,
                  var reveal = self.edgePeekReveal, !reveal.isExpanded else { return }
            self.edgePeekOpenWork = nil
            reveal.isExpanded = true
            self.edgePeekReveal = reveal
            panel.alphaValue = 1
        }
        edgePeekOpenWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60, execute: work)
    }

    private func visibleFrame(for screenFrame: CGRect) -> CGRect {
        NSScreen.screens.first { $0.frame == screenFrame }?.visibleFrame ?? screenFrame
    }

    /// Ends an edge peek from a drag that finished, with the same short
    /// grace window the docked shelf's own drag-end path uses, so a drop
    /// that is still landing on the panel gets to claim it (clearing
    /// `edgePeekMatch` via `noteInteraction()`) before this fires.
    private func endEdgePeekDrag() {
        guard edgePeekMatch != nil, edgePeekEndWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.edgePeekEndWork = nil
            self.retractEdgePeek()
        }
        edgePeekEndWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// Reverses an edge reveal, then orders the panel out after the card has
    /// collapsed. State is cleared only after `orderOut` so an ordinary shelf
    /// can never inherit the transition.
    private func retractEdgePeek() {
        guard edgePeekMatch != nil || edgePeekReveal != nil else { return }
        cancelEdgePeekWork()
        cancelAutoHide()
        pointerInsidePanel = false
        dropTargeted = false
        interactionDepth = 0
        edgePeekMatch = nil
        ShelfTooltipPopover.shared.hide()
        guard let panel, panel.isVisible, var reveal = edgePeekReveal,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            edgePeekReveal = nil
            panel?.orderOut(nil)
            panel?.animationBehavior = .default
            panel?.alphaValue = 1
            scheduleDockedSync()
            return
        }
        reveal.isExpanded = false
        edgePeekReveal = reveal
        let work = DispatchWorkItem { [weak self, weak panel] in
            guard let self, self.edgePeekRetractWork != nil else { return }
            self.edgePeekRetractWork = nil
            panel?.orderOut(nil)
            panel?.alphaValue = 1
            self.edgePeekReveal = nil
            panel?.animationBehavior = .default
            self.scheduleDockedSync()
        }
        edgePeekRetractWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: work)
    }

    /// Cancels every scheduled edge-reveal transition and restores the card
    /// before a normal show or hide takes ownership of the classic panel.
    private func finishEdgePeekReveal() {
        cancelEdgePeekWork()
        edgeDwellMatch = nil
        edgeDwellStart = nil
        edgePeekMatch = nil
        if edgePeekReveal != nil {
            edgePeekReveal = nil
            panel?.animationBehavior = .default
        }
        panel?.alphaValue = 1
    }

    private func cancelEdgePeekWork() {
        edgePeekEndWork?.cancel()
        edgePeekEndWork = nil
        edgePeekOpenWork?.cancel()
        edgePeekOpenWork = nil
        edgePeekRetractWork?.cancel()
        edgePeekRetractWork = nil
    }

    /// Called by the docked view when a drop lands on it: settle back to the
    /// pill with a brief green tick, so the catch reads without the card
    /// staying in the way.
    func dockDidAccept() {
        dockDwellStart = nil
        dockedTransition?.cancel()
        dockedTransition = nil
        dockedReveal = nil
        dockedJustCaught = true
        dockedCollapsed = true
        dockedForcedOpen = false
        dockedFlashWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.dockedJustCaught = false
            self.scheduleDockedSync()
        }
        dockedFlashWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
        scheduleDockedSync()
    }

    func expandDocked() {
        guard dockedFeatureOn else { summon(); return }
        // One shelf at a time: an explicit docked open takes over from a
        // classic panel left on screen.
        if isVisible { hide() }
        dockedTransition?.cancel()
        dockedTransition = nil
        guard !dockedExpanded else {
            dockedReveal = nil
            dockedPanel?.alphaValue = 1
            return
        }
        if itemCount == 0 { dockedForcedOpen = true }
        cancelPillReturn()
        pillHovered = false
        let pill = dockedPanel?.frame
        let animate = dockedVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animate {
            dockedPanel?.alphaValue = 0
            dockedReveal = EdgePeekReveal(origin: .top, isExpanded: false)
        }
        dockedCollapsed = false
        scheduleDockedSync()
        guard animate, let pill else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.dockedPanel, self.dockedExpanded else { return }
            self.dockedTransition = nil
            self.positionDocked(panel)
            let frame = panel.frame
            let origin = UnitPoint(
                x: min(1, max(0, (pill.midX - frame.minX) / max(1, frame.width))),
                y: min(1, max(0, (frame.maxY - pill.midY) / max(1, frame.height))))
            self.dockedReveal = EdgePeekReveal(origin: origin, isExpanded: false)
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60) { [weak self] in
                guard let self, self.dockedExpanded, self.dockedTransition == nil else { return }
                self.dockedReveal?.isExpanded = true
                self.dockedPanel?.alphaValue = 1
            }
        }
        dockedTransition = work
        DispatchQueue.main.async(execute: work)
    }

    func collapseDocked() {
        ShelfTooltipPopover.shared.hide()
        dockedTransition?.cancel()
        let finish = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.dockedTransition = nil
            // Present the full pill on the first frame, before the new
            // tracking area gets a chance to synthesize a mouse-enter.
            self.cancelPillReturn()
            self.pillHovered = true
            // AppKit shrinks the host from its top-left before the new pill
            // has a fitting size. Reveal it only after positionDocked anchors it.
            self.dockedPanel?.alphaValue = 0
            self.dockedCollapsed = true
            self.dockedReveal = nil
            if self.itemCount == 0 { self.dockedForcedOpen = false }
            self.scheduleDockedSync()
            DispatchQueue.main.async { [weak self] in self?.trackPillAfterCollapse() }
        }
        if dockedVisible, dockedReveal?.isExpanded == true, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            dockedTransition = finish
            dockedReveal?.isExpanded = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: finish)
        } else {
            finish.perform()
        }
    }

    func toggleDocked() {
        if dockedVisible, dockedExpanded {
            collapseDocked()
        } else {
            expandDocked()
        }
    }

    /// Keep Undo reachable when the last tile is removed. The docked shelf
    /// steps aside whenever the floating panel is visible.
    func syncDockedShelf() {
        let wanted = dockedFeatureOn && !isVisible
            && (itemCount > 0 || dockedDragActive || dockedForcedOpen
                || (dockedExpanded && dockedVisible && canUndoFilesEdit))
        guard wanted else { hideDocked(); return }
        let placement = ShelfDockPlacement.current()
        if dockedPlacement != placement {
            // Reposition again once the view has redrawn at its new size.
            dockedPlacement = placement
            scheduleDockedSync()
        }
        let panel = ensureDockedPanel()
        if panel.contentViewController == nil {
            let host = NSHostingController(rootView: DockedShelfView().environmentObject(self))
            host.sizingOptions = .preferredContentSize
            panel.contentViewController = host
        }
        positionDocked(panel)
    }

    private func hideDocked() {
        dockedTransition?.cancel()
        dockedTransition = nil
        cancelPillReturn()
        pillHovered = false
        movingPill = false
        if dockedReveal != nil { dockedReveal = nil }
        dockedForcedOpen = false
        guard let dockedPanel, dockedPanel.isVisible else { return }
        ShelfTooltipPopover.shared.hide()
        dockedPanel.orderOut(nil)
    }

    private func cancelPillReturn() {
        pillReturn?.cancel()
        pillReturn = nil
        if let pillExitMonitor { NSEvent.removeMonitor(pillExitMonitor) }
        pillExitMonitor = nil
    }

    private func trackPillAfterCollapse() {
        // On the left, the collapse button may be outside the resulting
        // pill. In that case no mouseExited arrives. Wait for actual motion.
        guard let panel = dockedPanel, panel.isVisible, !dockedExpanded, pillHovered,
              let screen = panel.screen,
              panel.frame.minX <= screen.frame.minX || panel.frame.maxX >= screen.frame.maxX,
              !panel.frame.contains(NSEvent.mouseLocation) else { return }
        let start = NSEvent.mouseLocation
        pillExitMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            guard let self, let panel = self.dockedPanel else { return }
            let mouse = NSEvent.mouseLocation
            guard hypot(mouse.x - start.x, mouse.y - start.y) > 3 else { return }
            self.hoverPill(panel.frame.contains(mouse))
        }
    }

    func hoverPill(_ inside: Bool) {
        guard !movingPill, !dockedExpanded, dockedVisible else { return }
        cancelPillReturn()
        if inside {
            guard !pillHovered else { return }
            pillHovered = true
            if let panel = dockedPanel { positionDocked(panel, slide: true) }
        } else {
            let work = DispatchWorkItem { [weak self] in
                guard let self, let panel = self.dockedPanel, panel.isVisible,
                      !self.movingPill, !self.dockedExpanded,
                      !panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.pillHovered = false
                self.positionDocked(panel, slide: true)
            }
            pillReturn = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42, execute: work)
        }
    }

    // Use the same edge alignment while tracking the mouse and after
    // release. The expanded card's safety inset must not push the pill in.
    private func pillFrame(_ frame: CGRect, on screen: NSScreen, revealed: Bool) -> CGRect {
        ShelfDockDragSupport.restingPill(frame,
            on: ShelfEdgeScreen(frame: screen.frame, visibleFrame: screen.visibleFrame),
            neighbors: NSScreen.screens.filter { $0.displayID != screen.displayID }.map(\.frame),
            revealed: revealed)
    }

    func moveDockedPill(centerX: CGFloat, top: CGFloat) {
        movingPill = true
        if pillTucked { pillTucked = false }
        cancelPillReturn()
        guard let panel = dockedPanel, let screen = NSScreen.withMouse else { return }
        let bounds = dockedFrame(centerX: centerX, top: top, size: panel.frame.size, screen: screen)
        let frame = pillFrame(bounds, on: screen, revealed: true)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    func finishDockedPillDrag() {
        movingPill = false
        defer {
            pillHovered = true
            scheduleDockedSync()
            if dockedPanel?.frame.contains(NSEvent.mouseLocation) != true { hoverPill(false) }
        }
        guard let panel = dockedPanel, let screen = panel.screen, screen.displayID != 0 else { return }
        let visible = screen.visibleFrame
        guard visible.width > 0, visible.height > 0 else { return }
        var positions = UserDefaults.standard.dictionary(forKey: DefaultsKey.shelfPillPosition) ?? [:]
        positions[dockedPlacement.rawValue] = [
            "displayID": Double(screen.displayID),
            "centerX": Double((panel.frame.midX - visible.minX) / visible.width),
            "topY": Double((panel.frame.maxY - visible.minY) / visible.height)
        ]
        UserDefaults.standard.set(positions, forKey: DefaultsKey.shelfPillPosition)
    }

    private var storedPill: (screen: NSScreen, x: CGFloat, top: CGFloat)? {
        guard let positions = UserDefaults.standard.dictionary(forKey: DefaultsKey.shelfPillPosition),
              let entry = positions[dockedPlacement.rawValue] as? [String: Double],
              let id = entry["displayID"], let x = entry["centerX"], let top = entry["topY"],
              x.isFinite, top.isFinite,
              let screen = NSScreen.screens.first(where: { Double($0.displayID) == id }) else { return nil }
        let visible = screen.visibleFrame
        return (screen, visible.minX + x * visible.width, visible.minY + top * visible.height)
    }

    private func dockedFrame(centerX: CGFloat, top: CGFloat, size: CGSize, screen: NSScreen) -> CGRect {
        let visible = screen.visibleFrame
        let topLimit = min(visible.maxY - 4, screen.frame.maxY - screen.safeAreaInsets.top)
        let x = max(visible.minX + 8, min(centerX - size.width / 2, visible.maxX - size.width - 8))
        let y = max(visible.minY + 8, min(top, topLimit) - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    private func positionDocked(_ panel: NSPanel, slide: Bool = false) {
        guard !movingPill else { return }
        let view = panel.contentViewController!.view
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        if let saved = storedPill {
            var frame = dockedFrame(centerX: saved.x, top: saved.top, size: size, screen: saved.screen)
            if !dockedExpanded {
                frame = pillFrame(frame, on: saved.screen, revealed: pillHovered || dockedJustCaught)
            }
            let tucked = !dockedExpanded && (frame.minX < saved.screen.frame.minX || frame.maxX > saved.screen.frame.maxX)
            if pillTucked != tucked { pillTucked = tucked }
            if slide && frame != panel.frame && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = pillHovered ? 0.17 : 0.23
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    panel.animator().setFrame(frame, display: true)
                }
                return
            }
            panel.setFrame(frame, display: true)
        } else {
            if pillTucked { pillTucked = false }
            let anchor = Self.statusItemFrameProvider?()
            let screen = anchor.flatMap { rect in
                NSScreen.screens.first { $0.frame.intersects(rect) }
            } ?? NSScreen.withMouse
            let visible = screen?.visibleFrame ?? NSScreen.pointerVisibleFrame
            let safeTop = screen.map { $0.frame.maxY - $0.safeAreaInsets.top } ?? visible.maxY
            panel.setFrame(dockedPlacement.frame(size: size, visible: visible, safeTop: safeTop, anchor: anchor),
                           display: true)
        }
        if !dockedExpanded || dockedReveal?.isExpanded != false { panel.alphaValue = 1 }
        panel.orderFrontRegardless()
    }

    /// Borderless Shelf panels need key status after a tile click so standard
    /// keyboard selection commands can reach them without activating the app.
    private final class KeyableShelfPanel: OverlayPanel, NSDraggingDestination, ShelfPresentationWindow {
        private(set) var shelfPresentationID = UUID()
        func retireFileActions() { shelfPresentationID = UUID() }

        override func orderOut(_ sender: Any?) {
            NotificationCenter.default.post(name: ShelfService.willHidePanel, object: self)
            retireFileActions()
            super.orderOut(sender)
        }

        func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            let shelf = ShelfService.shared
            let accepts = !shelf.isInternalDragActive && shelf.canAcceptPasteboard(sender.draggingPasteboard)
            shelf.setDropTargeted(accepts)
            return accepts ? .copy : []
        }

        func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }

        func draggingExited(_ sender: NSDraggingInfo?) { ShelfService.shared.setDropTargeted(false) }

        func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { draggingEntered(sender) != [] }

        func concludeDragOperation(_ sender: NSDraggingInfo?) { ShelfService.shared.setDropTargeted(false) }

        func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            defer { ShelfService.shared.setDropTargeted(false) }
            return ShelfService.shared.accept(draggingInfo: sender)
        }

        override var canBecomeKey: Bool { true }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
            if ShelfSelectionSupport.isClearSelectionShortcut(
                keyCode: event.keyCode,
                hasSelectionModifiers: !modifiers.isEmpty
            ) {
                ShelfService.shared.clearSelection()
                return true
            }
            if modifiers == [.command], event.charactersIgnoringModifiers?.lowercased() == "z",
               !(firstResponder is NSTextView), ShelfService.shared.canUndoFilesEdit {
                ShelfService.shared.undoFilesEdit()
                return true
            }
            if modifiers == [.command], event.charactersIgnoringModifiers?.lowercased() == "a" {
                ShelfService.shared.selectAllVisibleItems()
                return true
            }
            return super.performKeyEquivalent(with: event)
        }

        override func cancelOperation(_ sender: Any?) {
            ShelfService.shared.clearSelection()
        }
    }

    private func ensureDockedPanel() -> NSPanel {
        if let dockedPanel { return dockedPanel }
        let panel = KeyableShelfPanel(contentRect: .zero,
                                      styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.becomesKeyOnlyIfNeeded = true
        panel.registerForDraggedTypes(Self.tileDropTypes)
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        dockedPanel = panel
        return panel
    }

    // MARK: - Items

    // Keep one local undo step. Other content edits invalidate the snapshot,
    // so undo cannot overwrite a new drop, a merge or a drag out.
    private struct FilesUndo {
        let id = UUID()
        let items: [Item]
        let pins: Set<UUID>
        let expanded: Set<UUID>
        let selected: Set<UUID>
        let anchor: UUID?
    }

    @Published private var filesUndo: FilesUndo? {
        didSet {
            if items.isEmpty { scheduleDockedSync(); scheduleRefit() }
        }
    }
    var canUndoFilesEdit: Bool {
        filesUndo != nil && !isInternalDragActive
    }

    func removeFromFiles(_ ids: [UUID]? = nil) {
        guard !items.isEmpty, !isInternalDragActive else { return }
        withFilesUndo {
            if let ids { removeItems(ids) } else { clear() }
        }
    }

    private func sameFiles(as previous: [Item]) -> Bool {
        items.elementsEqual(previous) { $0.hasSameContent(as: $1, ignoringThumbnails: true) }
    }

    private func withFilesUndo(_ edit: () -> Void) {
        let snapshot = FilesUndo(items: items, pins: pinnedIDs, expanded: expandedBatches,
                                 selected: selection, anchor: selectionAnchor)
        edit()
        guard !sameFiles(as: snapshot.items) else { return }
        filesUndo = snapshot
        DispatchQueue.main.asyncAfter(deadline: .now() + 300) { [weak self, id = snapshot.id] in
            if self?.filesUndo?.id == id { self?.filesUndo = nil }
        }
    }

    func undoFilesEdit() {
        guard canUndoFilesEdit, let snapshot = filesUndo else { return }
        filesUndo = nil
        items = snapshot.items
        pinnedIDs = snapshot.pins
        expandedBatches = snapshot.expanded
        selection = snapshot.selected
        selectionAnchor = snapshot.anchor
        noteInteraction()
    }

    func removeItem(_ id: UUID) {
        var removed: [Item] = []
        removeItems(Set([id]), from: &items, removed: &removed)
        cleanSelectionState()
        retireOwnedPayloads(in: removed)
        noteInteraction()
        // A tooltip already showing for the removed tile, or a sibling
        // whose pile just changed shape, has nothing left to describe.
        // None of these removal paths (the close button, the trash
        // button, a drag-out) go through a tile's own mouseDown, the
        // only other place a showing tooltip gets hidden.
        ShelfTooltipPopover.shared.hide()
    }

    /// Removes several items at once — used after a successful drag-out so the
    /// tiles you dropped elsewhere leave the shelf.
    func removeItems(_ ids: [UUID]) {
        let set = Set(ids)
        var removed: [Item] = []
        removeItems(set, from: &items, removed: &removed)
        cleanSelectionState()
        retireOwnedPayloads(in: removed)
        noteInteraction()
        ShelfTooltipPopover.shared.hide()
    }

    /// Clears everything except pinned items, the way the clipboard history
    /// keeps its pinned entries. The tile's own remove button still takes a
    /// pinned item away.
    func clear() {
        shortcutSelectionRequests.invalidate()
        cancelPendingPromiseDeliveries()
        let protected = protectedIDs
        guard !protected.isEmpty else {
            let removed = items
            items = []
            selection = []
            selectionAnchor = nil
            expandedBatches = []
            retireOwnedPayloads(in: removed)
            noteInteraction()
            ShelfTooltipPopover.shared.hide()
            return
        }
        let removable = leafIDs(in: items).subtracting(protected)
        guard !removable.isEmpty else { return }
        removeItems(Array(removable))
    }

    func toggleItemPin(_ id: UUID) {
        guard item(withID: id) != nil else { return }
        filesUndo = nil
        if pinnedIDs.contains(id) { pinnedIDs.remove(id) } else { pinnedIDs.insert(id) }
        noteInteraction()
    }

    /// Pinned items and everything nested in a pinned pile.
    private var protectedIDs: Set<UUID> {
        guard !pinnedIDs.isEmpty else { return [] }
        return items(withIDs: pinnedIDs, in: items).reduce(into: pinnedIDs) { ids, item in
            ids.formUnion(allIDs(in: item.batchItems))
        }
    }

    func toggleSelection(_ id: UUID) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        selectionAnchor = id
        noteInteraction()
    }

    /// Adds the visible range between the last tile touched and this tile.
    /// Unioning preserves any deliberately accumulated non-contiguous items.
    func extendSelection(to id: UUID) {
        let visibleIDs = visibleItems.map(\.id)
        let range = ShelfSelectionSupport.rangeSelectionIDs(allIDs: visibleIDs,
                                                            anchorID: selectionAnchor,
                                                            targetID: id)
        guard !range.isEmpty else { return }
        selection.formUnion(range)
        selectionAnchor = id
        noteInteraction()
    }

    /// Selects every tile currently presented by the Shelf, including items
    /// exposed from expanded batches.
    func selectAllVisibleItems() {
        let visibleIDs = visibleItems.map(\.id)
        guard !visibleIDs.isEmpty else { return }
        selection.formUnion(visibleIDs)
        noteInteraction()
    }

    /// Returns every selection shape to a clean slate and discards the range
    /// anchor so the next Shift-click starts from the tile being clicked.
    func clearSelection() {
        guard !selection.isEmpty || selectionAnchor != nil else { return }
        selection.removeAll()
        selectionAnchor = nil
        noteInteraction()
    }

    func toggleBatchExpansion(_ id: UUID) {
        guard let batch = item(withID: id), batch.isBatch else { return }
        if expandedBatches.contains(id) {
            expandedBatches.remove(id)
            selection.subtract(allIDs(in: batch.batchItems))
        } else {
            expandedBatches.insert(id)
        }
        noteInteraction()
    }

    func selectedItems() -> [Item] {
        selectedItems(in: items)
    }

    func dragItemsForTile(_ id: UUID) -> [Item] {
        guard let live = item(withID: id) else { return [] }
        return dragItems(for: selection.contains(id) ? selectedItems() : [live])
    }

    func dragItems(for item: Item) -> [Item] {
        dragItems(for: [item])
    }

    func dragItems(for items: [Item]) -> [Item] {
        var result: [Item] = []
        var seen = Set<UUID>()
        for item in items {
            appendDragLeaves(from: item, to: &result, seen: &seen)
        }
        return result
    }

    /// Drag leaves whose payload can actually land somewhere: text and links
    /// always qualify, and a file whose path died gets one chance to heal
    /// through its bookmark (the file may only have been moved or renamed).
    /// A healed tile is updated in place; what stays dead never joins a
    /// session, because every destination would refuse the dead URL.
    ///
    /// Thin, synchronous wrapper over `ShelfFileResolution` for callers that
    /// already run off the main thread.
    func livingDragItems(in items: [Item]) -> [Item] {
        let resolution = ShelfFileResolution.resolve(Self.resolutionCandidates(items))
        let applied = Self.applying(resolution, to: items)
        // The tile swap rebuilds the tiles view; deferring it keeps the
        // rebuild away from the drag session or menu being built around the
        // old tile right now.
        if !applied.healed.isEmpty {
            DispatchQueue.main.async { [weak self] in self?.applyHealedFiles(resolution, to: items) }
        }
        return applied.living
    }

    private static func resolutionCandidates(_ items: [Item]) -> [ShelfFileResolution.Candidate] {
        items.compactMap(\.fileCandidate)
    }

    /// Puts a resolution back onto the items it came from: text and links pass
    /// through, dead files drop out, and healed files come back under the path
    /// their bookmark found.
    private static func applying(_ resolution: ShelfFileResolution.Result,
                                 to items: [Item]) -> (living: [Item], healed: [Item]) {
        var living: [Item] = []
        var healedItems: [Item] = []
        for item in items {
            guard case .file = item.payload else {
                living.append(item)
                continue
            }
            guard let file = resolution.file(for: item.id) else { continue }
            guard file.healed else {
                living.append(item)
                continue
            }
            let healed = Item(id: item.id, payload: .file(file.url),
                              title: file.title(replacing: item.title, at: item.fileCandidate?.url),
                              icon: item.icon, isImage: item.isImage,
                              hasContentThumbnail: item.hasContentThumbnail,
                              bookmark: file.bookmark ?? item.bookmark)
            living.append(healed)
            healedItems.append(healed)
        }
        return (living, healedItems)
    }

    /// Resolves a shelf bookmark without ever mounting drives or showing UI;
    /// nil when the file is truly gone.
    private static func resolvedBookmarkPath(_ bookmark: Data) -> String? {
        ShelfPersistenceSupport.resolvedBookmarkPath(bookmark)
    }

    /// Swaps an item in place wherever it lives, top level or inside a
    /// batch, keeping order, selection and expansion untouched.
    private func replaceItem(_ replacement: Item) {
        func replace(in items: inout [Item]) -> Bool {
            for index in items.indices {
                if items[index].id == replacement.id {
                    items[index] = replacement
                    return true
                }
                if case let .batch(children) = items[index].payload {
                    var mutable = children
                    if replace(in: &mutable) {
                        // Re-derives the pile's face from its children the way
                        // batchItem does, so a pile whose first child just
                        // patched in a thumbnail shows it too instead of
                        // keeping the icon from when the batch was built.
                        // Title is intentionally left untouched here.
                        let face = Self.batchFace(of: mutable)
                        items[index] = Item(id: items[index].id, payload: .batch(mutable),
                                            title: items[index].title,
                                            icon: face.icon ?? symbol("doc.on.doc"),
                                            isImage: items[index].isImage,
                                            hasContentThumbnail: face.hasContentThumbnail)
                        return true
                    }
                }
            }
            return false
        }
        var current = items
        if replace(in: &current) { items = current }
    }

    /// The action resolutions currently in flight, one per request. A request
    /// is bound to the files it was made for, so a right-click on another tile
    /// never receives the first selection's URLs; a repeat of the same request
    /// is absorbed because that walk's one result is its presentation.
    private var pendingFileActions = ShelfActionFlights<ShelfActionRequest>()

    private var menuRequests = ShelfContextMenuRequests<ShelfActionRequest, NSEvent>()
    private var menuResolution: ShelfFileResolution.Cancellation?
    private var menuApplications: DispatchWorkItem?

    private static func actionLeaves(_ leaves: [Item]) -> [ShelfActionLeaf] {
        leaves.map { item in
            guard case let .file(url) = item.payload else {
                return ShelfActionLeaf(id: item.id, path: nil)
            }
            return ShelfActionLeaf(id: item.id, path: url.path, bookmark: item.bookmark)
        }
    }

    /// The first selection change can replace the view before AppKit delivers
    /// the second click. Keep only the file and its weak presentation here.
    var firstFileClick: (file: ShelfFileResolution.Candidate, origin: ShelfActionOrigin)?

    /// A file click is independent of the toolbar's selection, including
    /// when the first click just added this file to a multi-selection.
    func resolveFileForOpening(_ file: ShelfFileResolution.Candidate, from origin: ShelfActionOrigin,
                               completion: @escaping (NSURL) -> Void) {
        guard let item = visibleItems.first(where: { $0.id == file.id }),
              item.fileCandidate == file, ShelfFileResolution.isLocalFile(file.url) else { return }
        let request = ShelfActionRequest(presentation: .openFile(file), leaves: Self.actionLeaves([item]), origin: origin)
        guard pendingFileActions.begin(request) else { return }
        ShelfFileResolution.resolve([file], on: Self.fileResolutionQueue) { [weak self] result in
            let reference = file.openingURL(in: result)
            let proposal = !result.cancelled && result.living.isEmpty ? file.replacementForConfirmation() : nil
            DispatchQueue.main.async {
                guard let self else { return }
                func isCurrent() -> Bool {
                    origin.isCurrent && self.visibleItems.first(where: { $0.id == file.id })?.fileCandidate == file
                }
                if let reference {
                    self.pendingFileActions.finish(request)
                    guard !result.cancelled, isCurrent() else { return }
                    completion(reference)
                    self.applyHealedFiles(result, to: [item])
                    return
                }
                guard let proposal, isCurrent(), self.confirmReplacement(proposal.url), isCurrent() else {
                    self.pendingFileActions.finish(request)
                    return
                }
                // The dialog can outlive another replacement or the entire
                // presentation. Recheck the selected file off the main thread.
                Self.fileResolutionQueue.async {
                    let current = file.replacementForConfirmation()
                    DispatchQueue.main.async {
                        self.pendingFileActions.finish(request)
                        guard let current, let confirmed = current.reference,
                              confirmed == proposal.reference, isCurrent() else { return }
                        completion(confirmed)
                        self.applyHealedFiles(.init(living: [current]), to: [item])
                    }
                }
            }
        }
    }

    private func confirmReplacement(_ url: URL) -> Bool {
        beginInteraction()
        defer { endInteraction() }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = ShelfReplacementStrings.question(L10n.shared.language)
        alert.informativeText = url.path
        alert.addButton(withTitle: L10n.shared.s.uninstallerCancel)
        alert.addButton(withTitle: L10n.shared.s.shelfActionOpen)
        alert.window.level = .popUpMenu
        return alert.runModal() == .alertSecondButtonReturn
    }

    /// Only toolbar actions consume path URLs for the current selection.
    func resolveActionFiles(_ presentation: ShelfActionPresentation, from origin: ShelfActionOrigin,
                            completion: @escaping ([URL]) -> Void) {
        guard presentation == .shareSheet || presentation == .mediaTools else { return }
        let leaves = dragItems(for: selectionOrEverything)
        let request = ShelfActionRequest(presentation: presentation, leaves: Self.actionLeaves(leaves), origin: origin)
        guard pendingFileActions.begin(request) else { return }
        ShelfFileResolution.resolve(Self.resolutionCandidates(leaves), on: Self.fileResolutionQueue) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.pendingFileActions.finish(request)
                guard origin.isCurrent, !result.cancelled else { return }
                if result.living.isEmpty, leaves.contains(where: \.holdsFile) {
                    self.retireMissing(result)
                }
                completion(result.livingURLs)
                self.applyHealedFiles(result, to: leaves)
            }
        }
    }

    /// Pin acts on the clicked tile even when Open acts on the whole selection.
    /// Keep that tile and its window until the menu returns, then apply any heal.
    func resolveTileMenu(startingAt item: Item, from origin: ShelfActionOrigin, event: NSEvent,
                         present: @escaping (ShelfMenuFiles, [ShelfMenuApplication], NSEvent) -> Void) {
        let leaves = dragItems(for: selection.contains(item.id) ? selectedItems() : [item])
        let key = ShelfActionRequest(presentation: .contextMenu, leaves: Self.actionLeaves(leaves),
                                     origin: origin, selection: selection)
        guard let ticket = menuRequests.begin(event, for: key) else { return }
        let isCurrent = { [weak self, id = item.id] in
            // Switching from A to B leaves A as the sole target of a click
            // on an unselected tile until SwiftUI replaces the old view.
            guard let self, origin.isCurrent, self.selection == key.selection else { return false }
            return Self.actionLeaves(self.dragItemsForTile(id)) == key.leaves
        }
        menuResolution?.cancel()
        menuApplications?.cancel()
        menuResolution = ShelfFileResolution.resolve(Self.resolutionCandidates(leaves), on: Self.fileResolutionQueue,
                                                     bindMenuFiles: true) {
            [weak self] result in
            let files = ShelfMenuFiles(result, isCurrent: isCurrent)
            DispatchQueue.main.async {
                guard let self, self.menuRequests.owns(ticket) else { return }
                self.menuResolution = nil
                guard isCurrent(), !result.cancelled else {
                    _ = self.menuRequests.finish(ticket)
                    return
                }
                self.menuApplications = ShelfMenuSupport.prepare(for: files.urls, on: Self.menuPreparationQueue) {
                    [weak self] applications in
                    DispatchQueue.main.async {
                        guard let self, let event = self.menuRequests.finish(ticket) else { return }
                        self.menuApplications = nil
                        guard isCurrent() else { return }
                        present(files, applications, event)
                        if isCurrent() { self.applyHealedFiles(result, to: leaves) }
                    }
                }
            }
        }
    }

    private func applyHealedFiles(_ resolution: ShelfFileResolution.Result, to items: [Item]) {
        for file in resolution.living where file.healed {
            guard let original = items.first(where: { $0.id == file.id }),
                  let current = item(withID: file.id), current.fileCandidate == original.fileCandidate else { continue }
            replaceItem(Item(id: current.id, payload: .file(file.url),
                             title: file.title(replacing: current.title, at: current.fileCandidate?.url),
                             icon: current.icon, isImage: current.isImage, hasContentThumbnail: current.hasContentThumbnail,
                             bookmark: file.bookmark ?? current.bookmark))
        }
    }

    /// Files on unmounted volumes come back with their drive, so they only
    /// sit the action out and are kept.
    private func retireMissing(_ resolution: ShelfFileResolution.Result) {
        QuickToolHUD.show(icon: "tray.full", message: L10n.shared.s.shelfFileMissing)
        guard !resolution.missingIDs.isEmpty else { return }
        removeItems(resolution.missingIDs)
    }

    /// Whether those same candidates hold a file at all. It never touches the
    /// disk and stops at the first one, so a button can ask on every redraw
    /// and stay disabled while the shelf holds only text and links.
    var hasFilesForActions: Bool {
        selectionOrEverything.contains(where: \.holdsFile)
    }

    private var selectionOrEverything: [Item] {
        selection.isEmpty ? items : selectedItems()
    }

    struct PreparedDrag {
        var living: [Item] = []
        var replacements: [(original: Item, healed: Item)] = []
        var missingIDs: [UUID] = []
        var containsPackageContent = false
    }

    /// Resolve each payload for this gesture. In particular, a cached permission
    /// to move a file must never survive a rename, symlink change or remount.
    func prepareDrag(_ items: [Item], completion: @escaping (PreparedDrag) -> Void) -> DispatchWorkItem? {
        guard items.contains(where: \.holdsFile) else {
            completion(PreparedDrag(living: items))
            return nil
        }
        // Lets the resolution notice a cancelled gesture even while it is busy
        // walking a slow volume; the work item itself stays owned by the caller.
        final class Cancellation {
            weak var work: DispatchWorkItem?
            var isCancelled: Bool { work?.isCancelled ?? true }
        }
        let cancellation = Cancellation()
        let work = DispatchWorkItem {
            let prepared = Self.readDragFiles(items) { cancellation.isCancelled }
            DispatchQueue.main.async { completion(prepared) }
        }
        cancellation.work = work
        Self.fileResolutionQueue.async(execute: work)
        return work
    }

    private static func readDragFiles(_ items: [Item],
                                      isCancelled: () -> Bool = { false }) -> PreparedDrag {
        let resolution = ShelfFileResolution.resolve(Self.resolutionCandidates(items),
                                                     wantsPackageContent: true,
                                                     isCancelled: isCancelled)
        guard !resolution.cancelled else { return PreparedDrag() }
        let applied = Self.applying(resolution, to: items)
        var prepared = PreparedDrag()
        prepared.living = applied.living
        prepared.missingIDs = resolution.missingIDs
        prepared.containsPackageContent = resolution.containsPackageContent
        prepared.replacements = applied.healed.compactMap { healed in
            items.first { $0.id == healed.id }.map { (original: $0, healed: healed) }
        }
        return prepared
    }

    func finishPreparingDrag(_ prepared: PreparedDrag) {
        if prepared.living.isEmpty {
            QuickToolHUD.show(icon: "tray.full", message: L10n.shared.s.shelfFileMissing)
            if !prepared.missingIDs.isEmpty { removeItems(prepared.missingIDs) }
        }
        // Replacing a healed tile rebuilds the view. Let its drag start first.
        if !prepared.replacements.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                for pair in prepared.replacements {
                    guard self.item(withID: pair.original.id)?.fileCandidate == pair.original.fileCandidate else { continue }
                    self.replaceItem(pair.healed)
                }
            }
        }
    }

    func beginInternalDrag(items draggedItems: [Item], from window: NSWindow?,
                           containsPackageContent: Bool) {
        internalDragWindow = window
        if let window, window === NotchService.shared.presentationWindow {
            NotchService.shared.fileDragChanged(true, internalDrag: true)
        }
        activeInternalDragIDs = draggedItems.map(\.id)
        internalDragWasMerged = false
        internalDragHoldsPackageContent = containsPackageContent
    }

    /// Where a tile drag is now, so the island can step aside once its
    /// tile leaves it.
    func internalDragMoved(to screenPoint: CGPoint) {
        guard !activeInternalDragIDs.isEmpty, let window = internalDragWindow,
              window === NotchService.shared.presentationWindow else { return }
        NotchService.shared.shelfDragMoved(to: screenPoint)
    }

    func finishInternalDrag(dropAccepted: Bool) -> [UUID] {
        defer {
            activeInternalDragIDs = []
            internalDragHoldsPackageContent = false
            internalDragWasMerged = false
            if let window = internalDragWindow, window === NotchService.shared.presentationWindow {
                NotchService.shared.fileDragChanged(false, internalDrag: true)
            }
            internalDragWindow = nil
        }
        guard dropAccepted, !internalDragWasMerged else { return [] }
        return activeInternalDragIDs
    }

    /// Completes a tile drag in one place so removal, dismissal, pinning and
    /// internal Shelf merges cannot drift apart across the AppKit views.
    func completeInternalDrag(dropAccepted: Bool) {
        let notch = NotchService.shared
        let source = internalDragWindow
        let fromNotch = source != nil && source === notch.presentationWindow
        let draggedIDs = finishInternalDrag(dropAccepted: dropAccepted)
        endInteraction()
        guard !draggedIDs.isEmpty else { return }

        let defaults = UserDefaults.standard
        let removableIDs = ShelfInteractionSupport.removableAfterDrag(draggedIDs, protectedIDs: protectedIDs)
        if ShelfInteractionSupport.shouldRemoveAfterDrag(
            dropAccepted: dropAccepted,
            draggedItemCount: removableIDs.count,
            removeAfterDrop: defaults.bool(forKey: DefaultsKey.shelfRemoveAfterDrop)) {
            removeItems(removableIDs)
        }
        if ShelfInteractionSupport.shouldCloseAfterDrag(
            dropAccepted: dropAccepted,
            draggedItemCount: draggedIDs.count,
            closeAfterDrop: defaults.bool(forKey: DefaultsKey.shelfCloseAfterDrop),
            pinned: fromNotch ? notch.pinned : isPinned) {
            if fromNotch {
                if notch.expanded, notch.selected == .files, !notch.showingAppPanel, !notch.showingSections {
                    notch.collapse()
                }
            } else if isVisible, let source, source === panel {
                hide()
            } else if dockedVisible, let source, source === dockedPanel {
                collapseDocked()
            }
        }
    }

    /// Reorder and ungroup both move leaves into a top-level slot. Split at
    /// the original insertion point before lifting to avoid index adjustments.
    private func moving(_ ids: Set<UUID>, to offset: Int) -> [Item]? {
        var lifted: [Item] = []
        func remainder(_ item: Item) -> Item? {
            guard case let .batch(children) = item.payload else {
                guard ids.contains(item.id) else { return item }
                lifted.append(item)
                return nil
            }
            let count = lifted.count
            let kept = children.compactMap(remainder)
            if lifted.count == count { return item }
            if kept.count <= 1 { return kept.first }
            return batchItem(id: item.id, children: kept)
        }
        let before = items.prefix(offset).compactMap(remainder)
        let after = items.dropFirst(offset).compactMap(remainder)
        guard !ids.isEmpty, lifted.count == ids.count else { return nil }
        return before + lifted + after
    }

    private func applySplit(_ order: [Item]) {
        let protected = protectedIDs
        withFilesUndo {
            items = order
            cleanSelectionState()
            // Transfer protection only where a pinned ancestor disappeared.
            let inherited = protected.subtracting(protectedIDs).intersection(allIDs(in: order))
            if !inherited.isEmpty { pinnedIDs.formUnion(inherited) }
        }
        ShelfTooltipPopover.shared.hide()
        noteInteraction()
    }

    func ungroup(_ id: UUID) {
        guard !isInternalDragActive, let pile = item(withID: id), pile.isBatch,
              let root = items.firstIndex(where: { $0.id == id || allIDs(in: $0.batchItems).contains(id) }),
              let order = moving(leafIDs(in: pile.batchItems), to: root + 1) else { return }
        applySplit(order)
    }

    // Children and top-level tiles cannot be rearranged as a single block.
    var canExtractDrag: Bool {
        guard !activeInternalDragIDs.isEmpty, !expandedBatches.isEmpty else { return false }
        let roots = Set(items.map(\.id))
        let moving = Set(activeInternalDragIDs)
        return moving.isDisjoint(with: roots) && moving.isSubset(of: Set(visibleItems.map(\.id)))
    }

    func tileDropPlacement(for targetID: UUID, dragToReorder: Bool) -> ShelfTileDropPlacement? {
        guard dragToReorder, !activeInternalDragIDs.isEmpty else { return .merge }
        guard items.contains(where: { $0.id == targetID }) else { return nil }
        let candidates = canExtractDrag ? visibleItems : items
        return ShelfReorderSupport.placement(in: candidates.map(\.id), moving: Set(activeInternalDragIDs), target: targetID)
    }

    private func reorderedItems(relativeTo targetID: UUID, placement: ShelfTileDropPlacement) -> [Item]? {
        guard placement != .merge, let index = items.firstIndex(where: { $0.id == targetID }),
              tileDropPlacement(for: targetID, dragToReorder: true) != nil else { return nil }
        return moving(Set(activeInternalDragIDs), to: index + (placement == .after ? 1 : 0))
    }

    /// A nil slot is occupied by the drag image. Preview the same operation
    /// as release without persisting intermediate orders or rebuilding tiles.
    func previewSlots(relativeTo targetID: UUID, placement: ShelfTileDropPlacement) -> [UUID?]? {
        guard let order = reorderedItems(relativeTo: targetID, placement: placement) else { return nil }
        let moving = Set(activeInternalDragIDs)
        return visibleItems(in: order).map { moving.contains($0.id) ? nil : $0.id }
    }

    func reorderInternalDrag(relativeTo targetID: UUID, placement: ShelfTileDropPlacement) -> Bool {
        guard let reordered = reorderedItems(relativeTo: targetID, placement: placement) else { return false }
        if canExtractDrag {
            applySplit(reordered)
        } else {
            items = reordered
            noteInteraction()
        }
        internalDragWasMerged = true // Internal drops never trigger drag-out removal.
        return true
    }

    /// Retaining a file in the Shelf after use must offer copy-only outside
    /// the app; otherwise a destination may move it and leave a stale saved
    /// URL. Internal drops remain moves so stacking still works naturally.
    func sourceOperationMask(for context: NSDraggingContext) -> NSDragOperation {
        if context == .withinApplication { return .move }
        let protected = protectedIDs
        return ShelfInteractionSupport.offersMoveOutside(
            removeAfterDrop: UserDefaults.standard.bool(forKey: DefaultsKey.shelfRemoveAfterDrop),
            dragIncludesPinned: activeInternalDragIDs.contains(where: protected.contains),
            dragIncludesPackageContent: internalDragHoldsPackageContent)
            ? [.copy, .move]
            : .copy
    }

    var isInternalDragActive: Bool {
        !activeInternalDragIDs.isEmpty
    }

    func canMergePasteboard(_ pasteboard: NSPasteboard, into targetID: UUID) -> Bool {
        if !activeInternalDragIDs.isEmpty {
            return canMergeInternalDrag(into: targetID)
        }
        return pasteboardCanCreateItem(pasteboard)
    }

    func mergePasteboard(_ pasteboard: NSPasteboard, into targetID: UUID) -> Bool {
        if !activeInternalDragIDs.isEmpty {
            return mergeInternalDrag(into: targetID)
        }
        return mergeExternalItems(items(from: pasteboard), into: targetID)
    }

    private func mergeExternalItems(_ additions: [Item], into targetID: UUID) -> Bool {
        guard !additions.isEmpty else { return false }
        guard merge(additions, into: targetID) else {
            discardOwnedPayloads(in: additions)
            return false
        }
        // Only a genuinely external drop counts as an add: mergeInternalDrag
        // reaches the shared merge below too, but that path is a removal
        // plus a reparent of an existing tile, not new content arriving.
        // Thumbnails follow the same line: a reparented tile was enrolled
        // when it first arrived, and keeps its id, so a decode still in
        // flight finds it again through the batch it just moved into.
        startContentThumbnails(for: additions)
        lastAddedID = dragItems(for: additions).last?.id
        addSerial &+= 1
        return true
    }

    func canAcceptPasteboard(_ pasteboard: NSPasteboard) -> Bool {
        AppFeature.shelf.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled)
            && pasteboardCanCreateItem(pasteboard)
    }

    func accept(pasteboard: NSPasteboard) -> Bool {
        let additions = items(from: pasteboard)
        guard !additions.isEmpty else { return false }
        return append(additions.count == 1 ? additions[0] : batchItem(children: additions))
    }


    /// Native destinations call this synchronously from performDragOperation,
    /// while the sender can still fulfill legacy file promises.
    func acceptDrop(pasteboard: NSPasteboard) -> Bool {
        guard AppFeature.shelf.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled) else { return false }
        let receivers = filePromiseReceivers(from: pasteboard)
        return receivers.isEmpty
            ? accept(pasteboard: pasteboard)
            : beginPromisedFileReceive(receivers, additions: nonPromisedItems(from: pasteboard), mergeInto: nil)
    }

    func accept(draggingInfo: NSDraggingInfo) -> Bool {
        let accepted = acceptDrop(pasteboard: draggingInfo.draggingPasteboard)
        if accepted { noteAcceptedDrop(draggingInfo) }
        return accepted
    }

    func merge(draggingInfo: NSDraggingInfo, into targetID: UUID) -> Bool {
        guard AppFeature.shelf.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled) else { return false }
        let pasteboard = draggingInfo.draggingPasteboard
        let receivers = filePromiseReceivers(from: pasteboard)
        let accepted = receivers.isEmpty
            ? mergePasteboard(pasteboard, into: targetID)
            : beginPromisedFileReceive(receivers, additions: nonPromisedItems(from: pasteboard), mergeInto: targetID)
        if accepted { noteAcceptedDrop(draggingInfo) }
        return accepted
    }

    /// A promised file reaches `append`, and with it `noteInteraction()`, only
    /// once its asynchronous delivery completes, which can be after the grace
    /// window in `endEdgePeekDrag` has retracted an edge peek. Noting the drop
    /// here clears `edgePeekMatch` first, so that retract does nothing.
    private func noteAcceptedDrop(_ draggingInfo: NSDraggingInfo) {
        if draggingInfo.draggingDestinationWindow === dockedPanel { dockDidAccept() }
        noteInteraction()
    }

    private func filePromiseReceivers(from pasteboard: NSPasteboard) -> [NSFilePromiseReceiver] {
        pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil)
            as? [NSFilePromiseReceiver] ?? []
    }

    private typealias DropCompanions = (items: [Item], positions: [Int],
                                        promises: [(position: Int, item: NSPasteboardItem)])

    private func beginPromisedFileReceive(_ receivers: [NSFilePromiseReceiver],
                                          additions companions: DropCompanions,
                                          mergeInto targetID: UUID?) -> Bool {
        let additions = companions.items
        let positions = companions.positions
        let promisePositions = companions.promises.map(\.position)
        // Each receiver promises at least one file. Some legacy receivers
        // promise more, so the actual count is checked again before adding.
        let available = ShelfPersistenceSupport.maxLeaves - itemCount - additions.reduce(0) { $0 + $1.leafCount }
        guard !receivers.isEmpty, receivers.count <= available,
              targetID.map({ item(withID: $0) != nil }) ?? true else {
            discardOwnedPayloads(in: additions)
            return false
        }
        let store = Self.storeDirectory ?? tempDir
        let id = UUID()
        guard let transfer = ShelfFilePromiseTransfer(temporaryDirectory: tempDir,
                                                      storeDirectory: store, maximumFiles: available,
                                                      completion: { [weak self] result in
            guard let self, self.promiseTransfers.removeValue(forKey: id) != nil else {
                ShelfFilePromiseTransfer.discard(result.urls, in: store)
                return
            }
            guard AppFeature.shelf.isAvailable,
                  UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled) else {
                ShelfFilePromiseTransfer.discard(result.urls, in: store)
                self.discardOwnedPayloads(in: additions)
                return
            }
            if let targetID, self.item(withID: targetID) == nil {
                ShelfFilePromiseTransfer.discard(result.urls, in: store)
                self.discardOwnedPayloads(in: additions)
                return
            }
            guard ShelfPersistenceSupport.canAdd(existingLeaves: self.itemCount,
                newLeaves: result.urls.count + additions.reduce(0) { $0 + $1.leafCount })
                || (result.urls.isEmpty && additions.isEmpty) else {
                ShelfFilePromiseTransfer.discard(result.urls, in: store)
                self.discardOwnedPayloads(in: additions)
                let strings = ShelfPromiseDeliveryStrings.localized(L10n.shared.language)
                self.reportPromiseDeliveryProblem(title: strings.fullTitle, body: strings.fullBody)
                return
            }
            let combined = additions + result.urls.map { self.fileItem(for: .init(shelving: $0), deferImageThumbnail: true) }
            let receivedItems = ShelfPasteboardSupport.mergedItemIndices(
                companionPositions: positions, receiverIndices: result.receiverIndices,
                promisePositions: promisePositions).map { combined[$0] }
            let added: Bool
            if receivedItems.isEmpty {
                added = true
            } else if let targetID {
                added = self.mergeExternalItems(receivedItems, into: targetID)
            } else {
                added = self.append(receivedItems.count == 1 ? receivedItems[0] : self.batchItem(children: receivedItems))
            }
            if !added { ShelfFilePromiseTransfer.discard(result.urls, in: store) }
            let strings = ShelfPromiseDeliveryStrings.localized(L10n.shared.language)
            if !added {
                self.reportPromiseDeliveryProblem(title: strings.fullTitle, body: strings.fullBody)
            } else if result.failed {
                self.reportPromiseDeliveryProblem(title: strings.failedTitle, body: strings.failedBody)
            }
        }) else {
            discardOwnedPayloads(in: additions)
            let strings = ShelfPromiseDeliveryStrings.localized(L10n.shared.language)
            reportPromiseDeliveryProblem(title: strings.failedTitle, body: strings.failedBody)
            return false
        }
        promiseTransfers[id] = (targetID, transfer, additions)
        guard transfer.receive(receivers, promisedItems: companions.promises.map(\.item),
                               imageName: L10n.shared.s.shelfItemImage) else {
            promiseTransfers.removeValue(forKey: id)
            discardOwnedPayloads(in: additions)
            return false
        }
        return true
    }

    private func cancelPendingPromiseDeliveries() {
        for entry in promiseTransfers.values {
            entry.transfer.cancel()
            discardOwnedPayloads(in: entry.additions)
        }
        promiseTransfers.removeAll()
    }

    private func cancelRemovedPromiseTargets() {
        let removed = promiseTransfers.filter { entry in
            entry.value.target.map { item(withID: $0) == nil } ?? false
        }
        for (id, entry) in removed {
            promiseTransfers.removeValue(forKey: id)
            entry.transfer.cancel()
            discardOwnedPayloads(in: entry.additions)
        }
    }

    private func reportPromiseDeliveryProblem(title: String, body: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = body
        alert.addButton(withTitle: ShelfPromiseDeliveryStrings.localized(L10n.shared.language).okButton)
        // A failed background delivery must not steal focus from another app.
        if let window = panel, window.isVisible {
            alert.beginSheetModal(for: window)
        } else if let window = dockedPanel, window.isVisible {
            alert.beginSheetModal(for: window)
        } else if let window = NotchService.shared.presentationWindow, window.isVisible {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    /// Generated files reuse the shelf's ordinary acceptance, capacity and thumbnails.
    @discardableResult
    func addFiles(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty, urls.allSatisfy(ShelfFileResolution.isLocalFile) else { return false }
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        return accept(pasteboard: pasteboard)
    }

    /// A picture another feature made, like a capture or an edited
    /// screenshot, kept in the shelf's own store under its name. It leaves
    /// with its item the way a pasted image does, so nothing is left behind
    /// in the person's folders. Nothing waits on its thumbnail, so that is
    /// decoded off the main thread. Answers the item's id, so the feature
    /// can take it back, as a discarded capture does.
    func shelveGeneratedFile(_ data: Data, named name: String) -> UUID? {
        guard AppFeature.shelf.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled),
              ShelfPersistenceSupport.canAdd(existingLeaves: itemCount, newLeaves: 1) else { return nil }
        let store = Self.storeDirectory ?? tempDir
        guard let url = ShelfPersistenceSupport.writeGeneratedFile(data, named: name, in: store) else {
            return nil
        }
        let item = fileItem(for: .init(shelving: url), deferImageThumbnail: true)
        guard append(item) else {
            ShelfFilePromiseTransfer.discard([url], in: store)
            return nil
        }
        return item.id
    }

    /// The pasteboard representation used when dragging an item out of the shelf.
    func pasteboardWriter(for item: Item) -> NSPasteboardWriting {
        switch item.payload {
        case let .file(url): return url as NSURL
        case let .text(text): return text as NSString
        case let .link(url): return url as NSURL
        case let .batch(items):
            guard let first = dragItems(for: items).first else { return item.title as NSString }
            return pasteboardWriter(for: first)
        }
    }

    /// `ImageThumbnailer.defaultPointSize` (20pt) is sized for a small
    /// generic icon elsewhere in the app; a shelf tile's own content-
    /// thumbnail well is bigger (64x50pt, see ShelfTilesView's iconWell),
    /// so a real image or video frame decoded at the smaller default looks
    /// visibly soft once stretched to fill it. Matches the well's own
    /// declared width for a bit of headroom over its 56pt inset content area.
    private static let contentThumbnailPointSize: CGFloat = 64

    private enum ContentThumbnailKind {
        case image
        case video
    }

    /// `deferImageThumbnail` skips the inline decode and leaves the tile
    /// wearing its fallback icon until `startContentThumbnails` gets to it.
    /// Restore sets it, since it can rebuild a whole saved shelf at once and
    /// should not hold launch for the sum of every image on it. A single
    /// interactive drop decodes inline instead, which is one file's worth of
    /// work and shows the real thumbnail immediately, unless the file is one
    /// `decodesCheaplyInline` rules out.
    private func fileItem(for file: ShelfFileResolution.Candidate, title: String? = nil,
                          deferImageThumbnail: Bool = false) -> Item {
        let url = file.url
        let isImage = Self.contentThumbnailKind(for: url) == .image
        let fallbackIcon = NSWorkspace.shared.icon(forFile: url.path)
        let inlineThumbnail = isImage && !deferImageThumbnail && Self.decodesCheaplyInline(url)
            ? ImageThumbnailer.thumbnail(for: url, pointSize: Self.contentThumbnailPointSize)
            : nil
        let icon = inlineThumbnail
            ?? ImageThumbnailer.thumbnail(for: fallbackIcon)
            ?? fallbackIcon
        // The flag tracks the icon actually in hand, so an unreadable image
        // (or one still decoding) is not sized as though it had a thumbnail.
        return Item(id: file.id, payload: .file(url), title: title ?? url.lastPathComponent,
                    icon: icon, isImage: isImage, hasContentThumbnail: inlineThumbnail != nil,
                    bookmark: file.bookmark)
    }

    /// Starts a real thumbnail decode for anything shelved wearing a fallback
    /// icon. Called once an item is actually in `items`, never from
    /// `fileItem`: a mixed-provider batch (see acceptMixedBatch) does not
    /// append anything until its slowest provider resolves, so a decode
    /// started at build time can finish while its own item is still nowhere
    /// to be found and have nothing to patch.
    private func startContentThumbnails(for newItems: [Item]) {
        for item in newItems {
            switch item.payload {
            case let .batch(children):
                startContentThumbnails(for: children)
            case let .file(url):
                guard !item.hasContentThumbnail,
                      let kind = Self.contentThumbnailKind(for: url) else { continue }
                patchContentThumbnail(for: url, id: item.id, kind: kind)
            default:
                continue
            }
        }
    }

    /// Nil for anything with no frame worth decoding. Classified by UTType
    /// rather than an extension list: it is the same question NSWorkspace
    /// already answers to pick the fallback icon, and a hand-kept list both
    /// misses container types (m2ts, mxf, ogv) and has to be maintained.
    private static func contentThumbnailKind(for url: URL) -> ContentThumbnailKind? {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) { return .video }
        return nil
    }

    /// Whether an image is cheap enough to decode on the drop itself. Raw
    /// camera files are not: they come off the sensor needing demosaicing
    /// rather than the subsampled downscale ImageIO gives a JPEG or a TIFF,
    /// and a drop should not wait on one. They take the async path instead,
    /// so the tile wears its generic icon for a moment and patches in.
    private static func decodesCheaplyInline(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return !type.conforms(to: .rawImage)
    }

    /// Decodes a real thumbnail off the main thread and swaps it in when it
    /// lands. The item is already shelved wearing its fallback icon, so
    /// nothing waits on the decode.
    private func patchContentThumbnail(for url: URL, id: UUID, kind: ContentThumbnailKind) {
        Task { @MainActor [weak self] in
            let size = Self.contentThumbnailPointSize
            let decoded: NSImage?
            switch kind {
            case .image: decoded = await ImageThumbnailer.thumbnail(for: url, pointSize: size)
            case .video: decoded = await VideoThumbnailer.thumbnail(for: url, pointSize: size)
            }
            guard let decoded, let self, let current = self.item(withID: id) else { return }
            self.replaceItem(Item(id: current.id, payload: current.payload,
                                  title: current.title, icon: decoded,
                                  isImage: current.isImage, hasContentThumbnail: true,
                                  bookmark: current.bookmark))
        }
    }

    private func imageItem(for image: NSImage) -> Item? {
        let icon = ImageThumbnailer.thumbnail(for: image, pointSize: Self.contentThumbnailPointSize)
            ?? symbol("photo")
        if let png = autoreleasepool(invoking: { () -> Data? in
            guard let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff) else { return nil }
            return rep.representation(using: .png, properties: [:])
        }), let url = storePayloadData(png, fileExtension: "png") {
            return Item(payload: .file(url), title: L10n.shared.s.shelfItemImage, icon: icon,
                       isImage: true, hasContentThumbnail: true, bookmark: ShelfFileResolution.bookmark(for: url))
        }
        return nil
    }

    private func gifItem(for data: Data) -> Item? {
        guard let url = storePayloadData(data, fileExtension: "gif") else { return nil }
        let icon = ImageThumbnailer.thumbnail(for: url, pointSize: Self.contentThumbnailPointSize)
            ?? symbol("photo")
        return Item(payload: .file(url), title: "GIF", icon: icon, isImage: true, hasContentThumbnail: true,
                    bookmark: ShelfFileResolution.bookmark(for: url))
    }

    /// Writes a pasted payload where it can outlive this run; only if the
    /// Application Support store is unavailable does it fall back to the temp
    /// dir (the item then works for this session, as it always did).
    private func storePayloadData(_ data: Data, fileExtension: String) -> URL? {
        let directory: URL
        if let store = Self.storeDirectory {
            PrivateFileStore.createDirectory(at: store)
            directory = store
        } else {
            directory = tempDir
        }
        let url = directory.appendingPathComponent("\(UUID().uuidString).\(fileExtension)")
        guard PrivateFileStore.write(data, to: url) else { return nil }
        return url
    }

    private func textItem(for string: String) -> Item? {
        guard let bounded = ShelfPersistenceSupport.boundedLiveText(string) else { return nil }
        let trimmed = bounded.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        let icon = symbol("doc.plaintext")
        return Item(payload: .text(bounded), title: String(firstLine.prefix(48)),
                    icon: icon, isImage: false)
    }

    private func linkItem(for url: URL) -> Item {
        Item(payload: .link(url), title: url.host ?? url.absoluteString, icon: symbol("link"), isImage: false)
    }

    @discardableResult
    private func append(_ item: Item) -> Bool {
        guard ShelfPersistenceSupport.canAdd(existingLeaves: itemCount,
                                             newLeaves: item.leafCount) else {
            discardOwnedPayloads(in: [item])
            return false
        }
        items.append(item)
        startContentThumbnails(for: [item])
        lastAddedID = item.id
        addSerial &+= 1
        noteInteraction()
        return true
    }

    /// What a pile shows: its first child's icon, and that child's thumbnail
    /// flag along with it. The two travel together because the flag drives
    /// the tile's image inset, and a real thumbnail drawn at the generic-icon
    /// inset is visibly undersized. Shared with `replaceItem`, which re-derives
    /// the same face after patching a child in place.
    private static func batchFace(of children: [Item]) -> (icon: NSImage?, hasContentThumbnail: Bool) {
        (children.first?.icon, children.first?.hasContentThumbnail ?? false)
    }

    private func batchItem(id: UUID = UUID(), children: [Item]) -> Item {
        // A merge promotes its target to a pile. Keep the pile's identity
        // for pins and pending drops, but give its original file a distinct
        // identity. This also repairs piles saved with the same ID twice.
        var children = children
        if let first = children.first, first.id == id {
            children[0] = Item(payload: first.payload, title: first.title, icon: first.icon,
                               isImage: first.isImage, hasContentThumbnail: first.hasContentThumbnail,
                               bookmark: first.bookmark)
        }
        let total = children.reduce(0) { $0 + $1.leafCount }
        let title = children.first.map { "\($0.title) +\(max(0, total - 1))" } ?? ""
        let face = Self.batchFace(of: children)
        return Item(id: id, payload: .batch(children), title: title,
                    icon: face.icon ?? symbol("doc.on.doc"), isImage: false,
                    hasContentThumbnail: face.hasContentThumbnail)
    }

    private func items(from pasteboard: NSPasteboard) -> [Item] {
        guard let entries = pasteboard.pasteboardItems, entries.count > 1 else {
            return singlePasteboardItems(from: pasteboard)
        }
        return entries.flatMap { items(from: $0) }
    }

    /// Positions are pasteboard item indexes, so promised files can be put
    /// back between the plain items they were dropped with.
    private func nonPromisedItems(from pasteboard: NSPasteboard) -> DropCompanions {
        var result: DropCompanions = ([], [], [])
        for (index, entry) in (pasteboard.pasteboardItems ?? []).enumerated() {
            if entry.types.contains(where: { ShelfPasteboardSupport.isFilePromiseType($0.rawValue) }) {
                result.promises.append((index, entry))
            } else {
                let found = items(from: entry)
                result.items += found
                result.positions += Array(repeating: index, count: found.count)
            }
        }
        return result
    }

    /// Preserve each item's file/image/link/text preference in a mixed drop.
    /// A short-lived private board lets AppKit decode its existing formats;
    /// promised items are read from the original drag board, never cloned.
    private func items(from item: NSPasteboardItem) -> [Item] {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let copy = ShelfPasteboardSupport.copyForDrop(item)
        guard !copy.types.isEmpty, board.writeObjects([copy]) else { return [] }
        return singlePasteboardItems(from: board)
    }

    private func singlePasteboardItems(from pasteboard: NSPasteboard) -> [Item] {
        let fileURLs = fileURLs(from: pasteboard)
        if !fileURLs.isEmpty {
            return fileURLs.map { fileItem(for: .init(shelving: $0)) }
        }
        if let gif = gifData(from: pasteboard),
           let item = gifItem(for: gif) {
            return [item]
        }
        if let image = NSImage(pasteboard: pasteboard),
           let item = imageItem(for: image) {
            return [item]
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [NSURL],
           let url = urls.map({ $0 as URL }).first(where: { !$0.isFileURL }) {
            return [linkItem(for: url)]
        }
        if let string = pasteboard.string(forType: .string),
           let item = textItem(for: string) {
            return [item]
        }
        return []
    }

    func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let fileOptions: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: fileOptions) as? [NSURL],
           !urls.isEmpty {
            return unique(urls.map { $0 as URL }.filter(ShelfFileResolution.isLocalFile))
        }
        if let paths = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String],
           !paths.isEmpty {
            return unique(paths.filter(ShelfFileResolution.isAbsolutePath).map { URL(fileURLWithPath: $0) })
        }
        return []
    }

    private func pasteboardCanCreateItem(_ pasteboard: NSPasteboard) -> Bool {
        if pasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil) {
            return ShelfPersistenceSupport.canAdd(existingLeaves: itemCount, newLeaves: 1)
        }
        if !fileURLs(from: pasteboard).isEmpty {
            return true
        }
        if pasteboardHasGIF(pasteboard) {
            return true
        }
        if pasteboardHasImage(pasteboard) {
            return true
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [NSURL],
           urls.contains(where: { !($0 as URL).isFileURL }) {
            return true
        }
        if let string = pasteboard.string(forType: .string),
           !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }

    private func gifData(from pasteboard: NSPasteboard) -> Data? {
        for type in pasteboard.types ?? [] {
            guard pasteboardTypeIsGIF(type),
                  let data = pasteboard.data(forType: type),
                  !data.isEmpty else {
                continue
            }
            return data
        }
        return nil
    }

    private func pasteboardHasGIF(_ pasteboard: NSPasteboard) -> Bool {
        (pasteboard.types ?? []).contains(where: pasteboardTypeIsGIF)
    }

    private func pasteboardHasImage(_ pasteboard: NSPasteboard) -> Bool {
        for type in pasteboard.types ?? [] {
            if pasteboardTypeIsGIF(type) { continue }
            if type == .png || type == .tiff { return true }
            if UTType(type.rawValue)?.conforms(to: .image) == true { return true }
        }
        return false
    }

    private func pasteboardTypeIsGIF(_ type: NSPasteboard.PasteboardType) -> Bool {
        type.rawValue == UTType.gif.identifier
            || UTType(type.rawValue)?.conforms(to: .gif) == true
    }

    private func unique(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private func canMergeInternalDrag(into targetID: UUID) -> Bool {
        guard !activeInternalDragIDs.isEmpty,
              !activeInternalDragIDs.contains(targetID),
              let target = item(withID: targetID)
        else { return false }
        let active = Set(activeInternalDragIDs)
        guard allIDs(in: target.batchItems).isDisjoint(with: active) else { return false }
        return !items(withIDs: active, in: items).isEmpty
    }

    private func mergeInternalDrag(into targetID: UUID) -> Bool {
        guard canMergeInternalDrag(into: targetID) else { return false }
        let sourceIDs = Set(activeInternalDragIDs)
        let additions = dragItems(for: items(withIDs: sourceIDs, in: items))
        guard !additions.isEmpty else { return false }

        var moved: [Item] = []
        removeItems(sourceIDs, from: &items, removed: &moved)
        guard merge(additions, into: targetID) else { return false }
        internalDragWasMerged = true
        // Bypasses the public removeItem/removeItems wrappers (it's
        // reparenting, not a user-facing removal), so it doesn't get the
        // tooltip-hide those centralize. A drag always starts with
        // mouseDown on the source tile, which already hides any showing
        // tooltip, so this is defense in depth rather than a live gap.
        ShelfTooltipPopover.shared.hide()
        return true
    }

    private func merge(_ additions: [Item], into targetID: UUID) -> Bool {
        let leaves = dragItems(for: additions)
        guard !leaves.isEmpty,
              ShelfPersistenceSupport.canAdd(existingLeaves: itemCount,
                                             newLeaves: leaves.count),
              leaves.allSatisfy({ $0.id != targetID }),
              merge(leaves, into: targetID, in: &items)
        else { return false }
        cleanSelectionState()
        noteInteraction()
        return true
    }

    private func merge(_ additions: [Item], into targetID: UUID, in items: inout [Item]) -> Bool {
        for index in items.indices {
            if items[index].id == targetID {
                switch items[index].payload {
                case let .batch(children):
                    items[index] = batchItem(id: items[index].id, children: children + additions)
                case .file, .text, .link:
                    items[index] = batchItem(id: items[index].id, children: [items[index]] + additions)
                }
                return true
            }

            guard case var .batch(children) = items[index].payload else { continue }
            if merge(additions, into: targetID, in: &children) {
                items[index] = batchItem(id: items[index].id, children: children)
                return true
            }
        }
        return false
    }

    private func retireOwnedPayloads(in removed: [Item]) {
        let urls = removed.flatMap { ownedPayloadURLs(in: $0) }
        guard !urls.isEmpty else { return }
        // An undo may have returned the payload to a live tile.
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(10 * 60)) {
            let referenced = self.items + (self.filesUndo?.items ?? [])
            let kept = Set(referenced.flatMap { self.ownedPayloadURLs(in: $0) })
            DispatchQueue.global(qos: .utility).async {
                for url in urls where !kept.contains(url) && self.isShelfOwnedFile(url) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
    }

    private func discardOwnedPayloads(in removed: [Item]) {
        let candidates = removed.flatMap { ownedPayloadURLs(in: $0) }
        let referencedPaths = Set(items.flatMap { ownedPayloadURLs(in: $0) }
            .map { $0.standardizedFileURL.path })
        let discardablePaths = ShelfPersistenceSupport.discardablePayloadPaths(
            candidatePaths: candidates.map { $0.standardizedFileURL.path },
            referencedPaths: referencedPaths)
        for url in candidates where discardablePaths.contains(url.standardizedFileURL.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Payload files the shelf itself wrote (pasted images and GIFs) and may
    /// therefore delete; files the user dropped are never touched.
    private func ownedPayloadURLs(in item: Item) -> [URL] {
        switch item.payload {
        case let .file(url):
            return isShelfOwnedFile(url) ? [url] : []
        case .text, .link:
            return []
        case let .batch(items):
            return items.flatMap { ownedPayloadURLs(in: $0) }
        }
    }

    private func removeItems(_ ids: Set<UUID>, from items: inout [Item], removed: inout [Item]) {
        var kept: [Item] = []
        for item in items {
            if ids.contains(item.id) {
                removed.append(item)
                continue
            }

            guard case var .batch(children) = item.payload else {
                kept.append(item)
                continue
            }

            removeItems(ids, from: &children, removed: &removed)
            if children.isEmpty {
                expandedBatches.remove(item.id)
            } else if children.count == 1 {
                expandedBatches.remove(item.id)
                // The pile dissolves into its last item, which keeps its pin.
                if pinnedIDs.contains(item.id) { pinnedIDs.insert(children[0].id) }
                kept.append(children[0])
            } else {
                kept.append(batchItem(id: item.id, children: children))
            }
        }
        items = kept
    }

    private func visibleItems(in items: [Item]) -> [Item] {
        var result: [Item] = []
        for item in items {
            result.append(item)
            if expandedBatches.contains(item.id), case let .batch(children) = item.payload {
                result.append(contentsOf: visibleItems(in: children))
            }
        }
        return result
    }

    private func selectedItems(in items: [Item]) -> [Item] {
        var result: [Item] = []
        for item in items {
            if selection.contains(item.id) { result.append(item) }
            if case let .batch(children) = item.payload {
                result.append(contentsOf: selectedItems(in: children))
            }
        }
        return result
    }

    private func appendDragLeaves(from item: Item, to result: inout [Item], seen: inout Set<UUID>) {
        switch item.payload {
        case .file, .text, .link:
            guard seen.insert(item.id).inserted else { return }
            result.append(item)
        case let .batch(items):
            for child in items {
                appendDragLeaves(from: child, to: &result, seen: &seen)
            }
        }
    }

    private func item(withID id: UUID) -> Item? {
        item(withID: id, in: items)
    }

    private func item(withID id: UUID, in items: [Item]) -> Item? {
        for item in items {
            if item.id == id { return item }
            if case let .batch(children) = item.payload,
               let found = self.item(withID: id, in: children) {
                return found
            }
        }
        return nil
    }

    private func items(withIDs ids: Set<UUID>, in items: [Item]) -> [Item] {
        var result: [Item] = []
        for item in items {
            if ids.contains(item.id) { result.append(item) }
            if case let .batch(children) = item.payload {
                result.append(contentsOf: self.items(withIDs: ids, in: children))
            }
        }
        return result
    }

    private func allIDs(in items: [Item]) -> Set<UUID> {
        var ids = Set<UUID>()
        for item in items {
            ids.insert(item.id)
            if case let .batch(children) = item.payload {
                ids.formUnion(allIDs(in: children))
            }
        }
        return ids
    }

    private func batchIDs(in items: [Item]) -> Set<UUID> {
        var ids = Set<UUID>()
        for item in items {
            if case let .batch(children) = item.payload {
                ids.insert(item.id)
                ids.formUnion(batchIDs(in: children))
            }
        }
        return ids
    }

    private func cleanSelectionState() {
        cancelRemovedPromiseTargets()
        let survivingIDs = allIDs(in: items)
        selection.formIntersection(survivingIDs)
        if let selectionAnchor, !survivingIDs.contains(selectionAnchor) {
            self.selectionAnchor = nil
        }
        expandedBatches.formIntersection(batchIDs(in: items))
        let survivingPins = pinnedIDs.intersection(survivingIDs)
        if survivingPins != pinnedIDs { pinnedIDs = survivingPins }
    }

    private func leafIDs(in items: [Item]) -> Set<UUID> {
        var ids = Set<UUID>()
        for item in items {
            if case let .batch(children) = item.payload {
                ids.formUnion(leafIDs(in: children))
            } else {
                ids.insert(item.id)
            }
        }
        return ids
    }

    private func cleanTemporaryFiles(keeping keptPaths: Set<String>, writtenBefore cutoff: Date) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: tempDir,
                                                        includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        for url in entries where isShelfOwnedFile(url)
            && !ShelfPersistenceSupport.containsKeptFile(under: url.path, keptPaths: keptPaths) {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            if modified < cutoff { try? fm.removeItem(at: url) }
        }
    }

    private func cleanLegacyTemporaryFiles() {
        let legacyDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("VorssaintShelf", isDirectory: true)
        guard legacyDir != tempDir,
              let entries = try? FileManager.default.contentsOfDirectory(at: legacyDir,
                                                                         includingPropertiesForKeys: nil)
        else { return }
        for url in entries where url.pathExtension.lowercased() == "png" {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func isShelfOwnedFile(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if path.hasPrefix(tempDir.standardizedFileURL.path + "/") { return true }
        guard let store = Self.storeDirectory else { return false }
        return path.hasPrefix(store.standardizedFileURL.path + "/")
    }

    private func symbol(_ name: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
    }

    // MARK: - Persistence

    /// Coalesces the saves of one mutation cycle into a single write. Gated
    /// until the restore lands so an early mutation cannot overwrite the saved
    /// shelf with a partial list.
    private func schedulePersist() {
        guard restoreCompleted, !persistScheduled else { return }
        persistScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.persistScheduled = false
            self.persistItems()
        }
    }

    private func persistItems() {
        let pinned = pinnedIDs
        let persisted = items.map { Self.persistedItem(from: $0, pinnedIDs: pinned) }
        Self.persistQueue.async {
            guard let data = try? JSONEncoder().encode(persisted) else { return }
            UserDefaults.standard.set(data, forKey: DefaultsKey.shelfItems)
        }
    }

    /// Restores the saved shelf off the main thread (file checks and image
    /// thumbnails touch the disk, and this runs at launch), merges it with
    /// anything added in the meantime, then sweeps payload files that lost
    /// their item (crash between write and save, or dropped at sanitizing).
    /// A blob this build cannot read whole — one that will not decode at all,
    /// and one that decoded with entries dropped — skips both the save-back
    /// and the sweep: it is a store this build cannot read, not a shelf the
    /// user emptied, and the entries it dropped still own payload files that
    /// the blob it kept still points at.
    private func restoreItems() {
        let sweepCutoff = Date()
        let data = UserDefaults.standard.data(forKey: DefaultsKey.shelfItems)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            // The disk work (decode, existence checks, unmounted-volume
            // handling) belongs off the main thread. Turning each entry into an
            // Item does not: it builds the icon with AppKit drawing,
            // NSWorkspace and SF Symbols, which are only safe on the main
            // thread, so that step waits for the hop below.
            var sanitized: [ShelfPersistedItem] = []
            let store = ShelfPersistenceSupport.load(data)
            switch store {
            case let .items(decoded), let .partial(decoded):
                sanitized = ShelfPersistenceSupport.sanitized(decoded, fileExists: { path in
                    if FileManager.default.fileExists(atPath: path) { return true }
                    // A file on an unmounted volume is not gone: the app can
                    // launch at login before an external or network drive
                    // appears, and dropping the item here would lose it the
                    // moment the pruned list is saved back.
                    if let volumeRoot = ShelfPersistenceSupport.unmountedVolumeRoot(of: path) {
                        return !FileManager.default.fileExists(atPath: volumeRoot)
                    }
                    return false
                }, resolveBookmark: Self.resolvedBookmarkPath)
            case .unreadable:
                break
            }
            DispatchQueue.main.async {
                let restored = sanitized.compactMap { self.restoredItem(from: $0) }
                let liveItemCount = self.itemCount
                self.restoreCompleted = true
                if !restored.isEmpty {
                    var remaining = max(0, ShelfPersistenceSupport.maxLeaves - self.itemCount)
                    let keptRestored = restored.filter { item in
                        guard item.leafCount <= remaining else { return false }
                        remaining -= item.leafCount
                        return true
                    }
                    self.items = keptRestored + self.items
                    let restoredPins = Self.pinnedIDs(in: sanitized)
                        .intersection(self.allIDs(in: keptRestored))
                    if !restoredPins.isEmpty { self.pinnedIDs.formUnion(restoredPins) }
                    self.startContentThumbnails(for: keptRestored)
                }
                // A store this build could not read whole is not an empty
                // shelf, and it is not the shelf either. Saving over it and
                // sweeping the payload files it still references would turn
                // entries this build cannot read into permanent loss — the
                // dropped entry's file is still there and still referenced,
                // unlike a `sanitized` drop, whose file is gone by definition.
                // Both wait for a launch that can read the store again.
                guard case .items = store else { return }
                if ShelfPersistenceSupport.needsPersistAfterRestore(
                    restoredIsEmpty: restored.isEmpty,
                    liveItemCount: liveItemCount) {
                    self.schedulePersist()
                }
                let keptPaths = Set(self.items.flatMap { self.ownedPayloadURLs(in: $0) }
                    .map(\.standardizedFileURL.path))
                DispatchQueue.global(qos: .utility).async {
                    self.sweepOwnedFiles(keeping: keptPaths, writtenBefore: sweepCutoff)
                }
            }
        }
    }

    private static func persistedItem(from item: Item, pinnedIDs: Set<UUID>) -> ShelfPersistedItem {
        let pinned = pinnedIDs.contains(item.id)
        switch item.payload {
        case let .file(url):
            return ShelfPersistedItem(id: item.id, kind: .file, title: item.title,
                                      path: ShelfFileResolution.isLocalFile(url) ? url.path : nil,
                                      bookmark: item.bookmark, pinned: pinned)
        case let .text(text):
            return ShelfPersistedItem(id: item.id, kind: .text, title: item.title, text: text,
                                      pinned: pinned)
        case let .link(url):
            return ShelfPersistedItem(id: item.id, kind: .link, title: item.title,
                                      url: url.absoluteString, pinned: pinned)
        case let .batch(children):
            return ShelfPersistedItem(id: item.id, kind: .batch, title: item.title,
                                      children: children.map { persistedItem(from: $0, pinnedIDs: pinnedIDs) },
                                      pinned: pinned)
        }
    }

    private static func pinnedIDs(in persisted: [ShelfPersistedItem]) -> Set<UUID> {
        persisted.reduce(into: Set<UUID>()) { ids, item in
            if item.pinned == true { ids.insert(item.id) }
            ids.formUnion(pinnedIDs(in: item.children ?? []))
        }
    }

    private func restoredItem(from persisted: ShelfPersistedItem) -> Item? {
        switch persisted.kind {
        case .file:
            guard let file = persisted.restoredFile else { return nil }
            return fileItem(for: file,
                            title: persisted.title.isEmpty ? nil : persisted.title,
                            deferImageThumbnail: true)
        case .text:
            guard let text = persisted.text else { return nil }
            let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
            let title = persisted.title.isEmpty ? String(firstLine.prefix(48)) : persisted.title
            return Item(id: persisted.id, payload: .text(text), title: title,
                        icon: symbol("doc.plaintext"), isImage: false)
        case .link:
            guard let raw = persisted.url, let url = URL(string: raw) else { return nil }
            let title = persisted.title.isEmpty ? (url.host ?? url.absoluteString) : persisted.title
            return Item(id: persisted.id, payload: .link(url), title: title,
                        icon: symbol("link"), isImage: false)
        case .batch:
            let children = (persisted.children ?? []).compactMap { restoredItem(from: $0) }
            guard !children.isEmpty else { return nil }
            guard children.count > 1 else { return children[0] }
            return batchItem(id: persisted.id, children: children)
        }
    }

    /// Deletes shelf-written payload files no restored item references, plus
    /// the temp dirs earlier versions used for pasted images. Only files
    /// written before the reference snapshot are touched: the sweep runs on a
    /// background queue, and a payload pasted between the snapshot and the
    /// enumeration must not be deleted out from under its fresh item.
    private func sweepOwnedFiles(keeping keptPaths: Set<String>, writtenBefore cutoff: Date) {
        let fm = FileManager.default
        if let store = Self.storeDirectory,
           let entries = try? fm.contentsOfDirectory(at: store,
                                                     includingPropertiesForKeys: [.contentModificationDateKey]) {
            for url in entries where !ShelfPersistenceSupport.containsKeptFile(under: url.path, keptPaths: keptPaths) {
                let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate ?? .distantPast
                if modified < cutoff {
                    try? fm.removeItem(at: url)
                }
            }
        }
        cleanTemporaryFiles(keeping: keptPaths, writtenBefore: cutoff)
        cleanLegacyTemporaryFiles()
    }

    // MARK: - Panel

    func toggle() {
        if NotchService.shared.openShelf(toggle: true) { return }
        isVisible ? hide() : summon()
    }

    /// With the option on and Finder in front, the shortcut brings the
    /// selected files along, like dragging them onto the shelf. Without a
    /// selection it keeps toggling, so the shortcut still closes the shelf.
    func handleShortcut() {
        guard shortcutMayAddFinderSelection,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        else {
            shortcutSelectionRequests.invalidate()
            toggle()
            return
        }
        let ticket = shortcutSelectionRequests.begin()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let urls = FinderBridge.selectionURLs()
            DispatchQueue.main.async {
                guard let self else { return }
                switch self.shortcutSelectionRequests.resolve(
                    ticket, urls: urls, stillAllowed: self.shortcutMayAddFinderSelection,
                    shelvedPaths: self.shelvedFilePaths) {
                case .discard:
                    return
                case .toggle:
                    self.toggle()
                case let .add(urls):
                    // A selection larger than the shelf holds is refused before
                    // every file gets an icon, a thumbnail and a bookmark on the
                    // main thread only to be thrown away.
                    guard ShelfPersistenceSupport.canAdd(existingLeaves: self.itemCount,
                                                         newLeaves: urls.count) else {
                        NSSound.beep()
                        self.toggle()
                        return
                    }
                    if self.addFiles(urls) { self.summon() } else { self.toggle() }
                }
            }
        }
    }

    /// The paths of the files on the shelf, piles included.
    private var shelvedFilePaths: Set<String> {
        Set(dragItems(for: items).compactMap { item -> String? in
            guard case let .file(url) = item.payload else { return nil }
            return url.standardizedFileURL.path
        })
    }

    private var shortcutMayAddFinderSelection: Bool {
        let defaults = UserDefaults.standard
        return AppFeature.shelf.isAvailable
            && defaults.bool(forKey: DefaultsKey.shelfEnabled)
            && defaults.bool(forKey: DefaultsKey.shelfShortcutEnabled)
            && defaults.bool(forKey: DefaultsKey.shelfShortcutAddsFinderSelection)
    }

    func togglePin() {
        guard isVisible else { return }
        isPinned.toggle()
        if isPinned {
            cancelAutoHide()
        } else {
            scheduleAutoHideIfIdle()
        }
    }

    /// Opens the classic shelf at the cursor. The shake and the shortcut mean
    /// "bring it to me, here", so they keep working exactly the same with the
    /// docked option on; the docked shelf just steps aside while this panel is
    /// up and comes back when it closes.
    func summon() {
        guard AppFeature.shelf.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.shelfEnabled) else { return }
        if NotchService.shared.openShelf() { return }
        let panel = ensurePanel()
        finishEdgePeekReveal()
        cancelAutoHide()
        position(panel)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        updatePointerInsidePanel()
        scheduleAutoHideIfIdle()
        scheduleDockedSync()
    }

    func hide() {
        resetAutoHide()
        isPinned = false
        panel?.orderOut(nil)
        ShelfTooltipPopover.shared.hide()
        scheduleDockedSync()
    }

    /// Handles the floating panel's explicit close button. Automatic hiding,
    /// shortcut toggling and collapsing the docked shelf keep their contents.
    func close() {
        if UserDefaults.standard.bool(forKey: DefaultsKey.shelfClearOnClose) {
            clear()
        }
        hide()
    }

    func noteInteraction() {
        guard panel?.isVisible == true else { return }
        cancelAutoHideFade()
        // Anything landing during an edge peek graduates it to an ordinary,
        // already expanded panel. Cancelling the reveal work first also
        // prevents the drag-end grace period from ordering the caught panel
        // back out.
        if edgePeekMatch != nil || edgePeekReveal != nil {
            finishEdgePeekReveal()
        }
        scheduleAutoHideIfIdle()
    }

    func setPointerInsidePanel(_ inside: Bool) {
        pointerInsidePanel = inside
        if inside {
            cancelAutoHide()
        } else {
            scheduleAutoHideIfIdle()
        }
    }

    func setDropTargeted(_ targeted: Bool) {
        guard dropTargeted != targeted else { return }
        dropTargeted = targeted
        if targeted {
            cancelAutoHide()
        } else {
            scheduleAutoHideIfIdle()
        }
    }

    func beginInteraction() {
        interactionDepth += 1
        cancelAutoHide()
    }

    func endInteraction() {
        interactionDepth = max(0, interactionDepth - 1)
        scheduleAutoHideIfIdle()
    }

    private func resetAutoHide() {
        cancelAutoHide()
        pointerInsidePanel = false
        dropTargeted = false
        interactionDepth = 0
        finishEdgePeekReveal()
    }

    private func cancelAutoHide() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        cancelAutoHideFade()
    }

    private func cancelAutoHideFade() {
        autoHideFadeTimer?.invalidate()
        autoHideFadeTimer = nil
        autoHideFadeStart = nil
        panel?.alphaValue = 1
    }

    private var shouldHoldOpen: Bool {
        isPinned || !items.isEmpty || pointerInsidePanel || dropTargeted || interactionDepth > 0
            || edgePeekMatch != nil
    }

    private func scheduleAutoHideIfIdle() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        guard panel?.isVisible == true, !shouldHoldOpen else { return }

        autoHideTimer = Timer.scheduledTimer(withTimeInterval: autoHideDelay, repeats: false) { [weak self] _ in
            self?.autoHideIfIdle()
        }
        autoHideTimer?.tolerance = 0.5
    }

    private func autoHideIfIdle() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        updatePointerInsidePanel()
        guard panel?.isVisible == true else { return }
        guard !shouldHoldOpen else {
            scheduleAutoHideIfIdle()
            return
        }
        fadeOutAndHide()
    }

    private func updatePointerInsidePanel() {
        guard let panel, panel.isVisible else {
            pointerInsidePanel = false
            return
        }
        pointerInsidePanel = panel.frame.contains(NSEvent.mouseLocation)
    }

    private func fadeOutAndHide() {
        guard let panel, panel.isVisible else { return }
        autoHideFadeTimer?.invalidate()
        autoHideFadeStart = Date()
        panel.alphaValue = 1

        autoHideFadeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
            guard let self, let panel = self.panel, panel.isVisible else {
                timer.invalidate()
                return
            }
            self.updatePointerInsidePanel()
            guard !self.shouldHoldOpen else {
                timer.invalidate()
                self.autoHideFadeTimer = nil
                self.autoHideFadeStart = nil
                panel.alphaValue = 1
                self.scheduleAutoHideIfIdle()
                return
            }
            let elapsed = Date().timeIntervalSince(self.autoHideFadeStart ?? Date())
            let progress = min(1, elapsed / self.autoHideFadeDuration)
            panel.alphaValue = 1 - CGFloat(progress)
            guard progress >= 1 else { return }
            timer.invalidate()
            self.autoHideFadeTimer = nil
            self.autoHideFadeStart = nil
            panel.orderOut(nil)
            ShelfTooltipPopover.shared.hide()
            panel.alphaValue = 1
            self.pointerInsidePanel = false
            self.dropTargeted = false
            self.interactionDepth = 0
            self.finishEdgePeekReveal()
            // The classic panel leaving is the docked shelf's cue to return.
            self.scheduleDockedSync()
        }
        autoHideFadeTimer?.tolerance = 0.02
    }

    /// Re-fits the panel to its content (anchored at the top-left) after items
    /// change while it's on screen — e.g. dropping a file onto a shelf that was
    /// summoned empty by a shake. Deferred so SwiftUI lays out first.
    private func scheduleRefit() {
        DispatchQueue.main.async { [weak self] in self?.refitIfVisible() }
    }

    /// Keeps the docked shelf in step with the items: appears with the first
    /// one, re-anchors as its height changes, and hides when the last leaves.
    /// Deferred so SwiftUI has laid the new content out before we measure.
    private func scheduleDockedSync() {
        DispatchQueue.main.async { [weak self] in self?.syncDockedShelf() }
    }

    private func refitIfVisible() {
        guard let panel, panel.isVisible else { return }
        let view = panel.contentViewController!.view
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        // A drop adds the footer to a formerly empty panel. Keep it on screen
        // even when the initial drag was at the very bottom of the display.
        let visible = panel.screen?.visibleFrame ?? NSScreen.pointerVisibleFrame
        let x = max(visible.minX, min(panel.frame.minX, visible.maxX - size.width))
        let y = max(visible.minY, min(panel.frame.maxY, visible.maxY) - size.height)
        panel.setFrame(NSRect(origin: CGPoint(x: x, y: y), size: size), display: true)
    }

    private func position(_ panel: NSPanel) {
        let view = panel.contentViewController!.view
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.pointerVisibleFrame
        var x = mouse.x - size.width / 2
        var y = mouse.y - size.height - 16
        x = min(max(screen.minX + 8, x), screen.maxX - size.width - 8)
        y = min(max(screen.minY + 8, y), screen.maxY - size.height - 8)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = KeyableShelfPanel(contentRect: .zero,
                                      styleMask: [.borderless, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.becomesKeyOnlyIfNeeded = true
        panel.registerForDraggedTypes(Self.tileDropTypes)
        panel.hasShadow = false
        // Not movable by background: dragging a tile must start an item drag,
        // not move the whole panel.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingController(rootView: ShelfView().environmentObject(self))
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        self.panel = panel
        return panel
    }
}
