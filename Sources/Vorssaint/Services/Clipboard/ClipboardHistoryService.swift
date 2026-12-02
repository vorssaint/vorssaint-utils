// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftUI
import os

enum ClipboardHistoryMoveDirection {
    case up
    case down
}

/// Opt-in clipboard history. It records plain text and, optionally, copied
/// images and files; keeps a small local history. Confidential pasteboard
/// content is excluded; guessing sensitive text is a separate opt-in.
final class ClipboardHistoryService: ObservableObject {
    static let shared = ClipboardHistoryService()

    @Published private(set) var entries: [ClipboardHistoryEntry] = [] {
        didSet {
            entriesStamp &+= 1
            prunePasteStack()
            searchCache.prune(keeping: entries)
            // The result array holds full entry texts, so a cleared or edited
            // history's content must not linger in it until the next search.
            filterCache.removeAll()
            for work in deferredSearchWork.values { work.cancel() }
            deferredSearchWork.removeAll()
            // Keeps latestPasteboardEntry from outliving the entry it points
            // to: removing it, clearing recent/all, or trimming to a smaller
            // limit must stop the preview from claiming stale content is
            // still the latest copy. Editing history does not rewrite the
            // pasteboard, so only unchanged content may keep its preview.
            if let current = latestPasteboardEntry {
                latestPasteboardEntry = entries.first {
                    $0.id == current.id && $0.text == current.text
                }
            }
        }
    }
    /// The entry most recently put on the system pasteboard, whether from a
    /// fresh external copy or from reusing an existing entry. This is what
    /// the optional "show latest copy" menu bar item follows instead of
    /// `entries.first`, which is wrong whenever anything is pinned, since
    /// pinned entries always sort first there.
    @Published private(set) var latestPasteboardEntry: ClipboardHistoryEntry?
    let capturedEntry = PassthroughSubject<ClipboardHistoryEntry, Never>()
    @Published private(set) var isRunning = false
    @Published private(set) var shortcutRegistrationFailed = false
    @Published private(set) var quickBatchEntryIDs: Set<UUID> = []
    @Published private var pasteStackStatus = ClipboardPasteStack.Status()
    var pasteStackCount: Int { pasteStackStatus.count }
    private let pasteStack = OSAllocatedUnfairLock(initialState: ClipboardPasteStack())
    @Published var quickQuery = "" {
        didSet {
            guard quickQuery != oldValue else { return }
            let previousSurface = quickSearchSurface(matching: oldValue, expanded: quickShelfSearchExpanded)
            cancelSearch(on: previousSurface)
            if previousSurface != quickSearchSurface { clearQuickBatchSelection() }
            quickSourcePickerPresented = false
            quickTypePickerPresented = false
            resetQuickSelection()
        }
    }
    @Published private(set) var quickShelfSearchExpanded = false {
        didSet {
            let previousSurface = quickSearchSurface(matching: quickQuery, expanded: oldValue)
            guard previousSurface != quickSearchSurface else { return }
            cancelSearch(on: previousSurface)
            clearQuickBatchSelection()
            resetQuickSelection()
        }
    }
    @Published var quickSourcePickerPresented = false
    @Published var quickTypePickerPresented = false
    @Published private(set) var quickFilter = ClipboardShelfFilter()
    @Published private(set) var quickShelfEdge = ClipboardShelfEdge.bottom
    @Published private(set) var quickShelfTopInset: CGFloat = 0
    @Published private(set) var quickShelfPresented = false
    @Published private(set) var quickShelfClick = ClipboardShelfClick.select
    @Published private(set) var pinboards = ClipboardPinboard.decode(
        UserDefaults.standard.data(forKey: DefaultsKey.clipboardPinboards)
    )

    var quickSourceBundleID: String? { quickFilter.bundleID }
    var quickShelfIsVertical: Bool { quickLayout == .cards && quickShelfEdge.isVertical }

    /// The highlighted entry itself, not its row: a copy arriving while the
    /// window is open inserts above it, and a position would then point at
    /// a different entry than the one Return is about to paste.
    @Published private(set) var quickSelectionID: UUID?
    @Published private(set) var quickSelectionIsVisible = false
    @Published private(set) var quickWindowPresentationID = UUID()
    @Published var shelfThumbnails = ClipboardShelfThumbnails<ClipboardShelfLinkSnapshot>()
    @Published private(set) var quickPreviewPresented = UserDefaults.standard.bool(
        forKey: DefaultsKey.clipboardHistoryQuickPreview
    )
    /// Read again on every opening, so the window's frame and its content
    /// always agree, even if the setting changes while it is open.
    @Published private(set) var quickLayout = ClipboardHistoryLayout.current()
    /// ⌘ held over the shelf: its cards show their ⌘1 to ⌘9.
    @Published private(set) var quickCommandHeld = false

    private var timer: Timer?
    /// Entries age out with nothing new copied, so the retention window is
    /// also checked on its own clock instead of only after each capture.
    private var retentionTimer: Timer?
    /// The entry open in the preview editor. Expiring it mid-edit would swap
    /// the preview and throw the unsaved draft away, so the retention window
    /// skips it until the editor lets go; the next trim then applies as usual.
    var editingEntryID: UUID?
    private var lastChangeCount = 0
    /// Only an explicitly temporary write can make the previous clipboard's
    /// return silent. Ordinary copies never establish a pending restore.
    private var pendingRestore: (previous: ClipboardHistoryEntry, at: Date)?
    /// The poll reads the pasteboard off the main thread: while a password
    /// prompt is up the pasteboard server can take seconds to answer, and a
    /// blocked main thread stalls every event tap with it, so typing freezes
    /// system wide (issue #189). The shared access lane also keeps the URL
    /// cleaner from touching AppKit's mutable pasteboard cache concurrently.
    private var captureState = ClipboardHistoryCaptureState()
    /// Keep at most one history write queued or executing, even after its
    /// caller timed out. A blocked provider cannot accumulate user actions.
    @Published private var copyInFlight = false
    private static let pasteboardTimeout: TimeInterval = 5
    private var panel: NSPanel?
    // Visible card bounds are measured from the shelf's top-left corner.
    var quickCardFrames: [UUID: CGRect] = [:]
    @Published private var shelfPreviewPanel: ClipboardShelfPreviewPanel?

    private var quickShelfPrivacyEnabled: Bool {
        quickLayout == .cards && panel?.isVisible == true
            && UserDefaults.standard.bool(forKey: DefaultsKey.clipboardShelfPrivacyMode)
    }

    var canLoadShelfThumbnails: Bool {
        quickShelfPresented && shelfPreviewPanel == nil && !quickShelfPrivacyEnabled
    }
    private let shelfPasteSession = OSAllocatedUnfairLock(initialState: UUID())
    private var panelResizeObserver: NSObjectProtocol?
    private var panelMoveObserver: NSObjectProtocol?
    private var adjustingPanelFrame = false
    private var shelfIsClosing = false
    private var reopenWhenShelfCloses = false
    var focusedShelfLinkPreviewID: UUID?
    var quickPinboardEditorIsActive = false
    var quickFilterChoiceIsFocused = false
    private var panelSizeLimit: ClipboardPanelSizeLimit?
    private var keyMonitor: Any?
    private var modifierMonitor: Any?
    private var localClickMonitor: Any?
    private var outsideClickMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var registeredShortcut: GlobalShortcut?
    private var pasteTargetApp: NSRunningApplication?

    var quickPasteTargetName: String? {
        guard let app = pasteTargetApp, !app.isTerminated else { return nil }
        return app.localizedName
    }
    private var promptedForAccessibility = false
    /// Writes coalesce per mutation cycle; the JSON encode and the disk write
    /// stay off the main thread (a full history of long texts is real work),
    /// serialized so blobs land in mutation order.
    private static let persistQueue = DispatchQueue(label: "com.vorssaint.utils.clipboard-persist",
                                                    qos: .utility)
    private var persistScheduled = false
    private var persistenceGeneration = 0
    /// True while the history still lives in the legacy UserDefaults blob;
    /// only a store-file write that really landed retires that blob, so a
    /// crash mid-migration never loses entries.
    private var migrateLegacyBlob = false

    private init() {
        load()
    }

    func syncWithPreferences() {
        if AppFeature.clipboardHistory.isAvailable,
           UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryEnabled) {
            start()
            syncHotkey()
        } else {
            stop()
            unregisterHotkey()
        }
    }

    /// Skips capturing pasteboard changes up to the given change count. Quick
    /// tools that rewrite the pasteboard transiently (paste as plain text)
    /// use this so their intermediate writes never churn the history.
    func ignoreNextChange(upTo changeCount: Int) {
        lastChangeCount = max(lastChangeCount, changeCount)
    }

    /// ClipboardAutoClearService calls this after it actually empties the
    /// system pasteboard, so the menu bar preview stops showing content that
    /// is no longer there. Deliberately separate from ignoreNextChange:
    /// a transient rewrite-then-restore (paste as plain text) also calls
    /// that, but the pasteboard's real content never changed there, so the
    /// preview must not clear in that case.
    func pasteboardWasCleared() {
        latestPasteboardEntry = nil
    }

    func copy(_ entry: ClipboardHistoryEntry, completion: @escaping (Bool) -> Void) {
        copy([entry], completion: completion)
    }

    func copy(_ selectedEntries: [ClipboardHistoryEntry], completion: @escaping (Bool) -> Void) {
        copyEntries(selectedEntries) { completion($0 != nil) }
    }

    private func copyEntries(_ selectedEntries: [ClipboardHistoryEntry], plainText: String? = nil,
                             expectedChangeCount: Int? = nil, canStartWrite: (() -> Bool)? = nil, completion: @escaping (Int?) -> Void) {
        guard !selectedEntries.isEmpty else {
            completion(nil)
            return
        }
        writeToPasteboard(selectedEntries, plainText: plainText, expectedChangeCount: expectedChangeCount,
                          canStartWrite: canStartWrite) { [weak self] changeCount in
            if changeCount != nil {
                self?.touch(selectedEntries.map(\.id))
                // A single-entry selection mirrors the entry above; a real
                // batch no longer matches any one saved entry's text, so the
                // menu bar preview goes blank instead of keeping a stale
                // single-entry snapshot on display.
                self?.latestPasteboardEntry = plainText == nil && selectedEntries.count == 1
                    ? selectedEntries[0] : nil
            }
            completion(changeCount)
        }
    }

    /// Failure includes an expired request. The lane remains serialized and
    /// admission stays occupied until the underlying operation actually ends.
    private func writeToPasteboard(_ list: [ClipboardHistoryEntry], plainText: String?,
                                   expectedChangeCount: Int?, canStartWrite: (() -> Bool)?, completion: @escaping (Int?) -> Void) {
        guard !copyInFlight,
              let write = plainText.map(ClipboardHistoryWrite.text) ?? Self.plannedWrite(for: list) else {
            completion(nil)
            return
        }
        copyInFlight = true
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { isExpired in
            write.write(to: NSPasteboard.general, expectedChangeCount: expectedChangeCount, canStart: canStartWrite,
                        isExpired: isExpired)
        }, then: { result in
            completion(result?.succeeded == true ? result?.changeCount : nil)
        }, didFinish: { [weak self] result in
            guard let self else { return }
            self.copyInFlight = false
            // Consume our mutation even if result delivery already expired.
            // This also excludes a partial write whose required format failed.
            if let result {
                self.lastChangeCount = max(self.lastChangeCount, result.changeCount)
            }
        })
    }

    /// What to put on the pasteboard once it is cleared, or nil when the
    /// content is gone (image purged from the store, files deleted or on an
    /// ejected volume) and the copy must abort with the user's clipboard
    /// intact. Resolving on the caller's thread also keeps the AppKit work a
    /// write may need — RTFD attachments, TIFF rendering — on the main thread
    /// it has always run on; only the pasteboard calls move to the lane.
    private static func plannedWrite(for list: [ClipboardHistoryEntry])
        -> ClipboardHistoryWrite? {
        if list.count == 1, let entry = list.first {
            switch entry.kind {
            case .text:
                return .text(entry.text)
            case .image:
                guard let name = entry.imageFile,
                      let data = ClipboardImageStore.imageData(named: name) else { return nil }
                // TIFF alongside PNG: some paste targets only take TIFF.
                let tiff = NSBitmapImageRep(data: data)?.tiffRepresentation
                return .image(png: data, tiff: tiff)
            case .files:
                let urls = entry.filePaths
                    .map { URL(fileURLWithPath: $0) }
                    .filter { FileManager.default.fileExists(atPath: $0.path) }
                guard !urls.isEmpty else { return nil }
                return .files(urls as [NSURL])
            }
        }

        // Batches: an all-files selection pastes as the files themselves; a
        // selection with images pastes as rich text with the images embedded;
        // anything else combines as text (files contribute paths).
        switch ClipboardHistoryBatch.pasteMode(for: list) {
        case let .files(paths):
            let urls = paths.map { URL(fileURLWithPath: $0) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !urls.isEmpty else { return nil }
            return .files(urls as [NSURL])
        case let .text(combined):
            return .text(combined)
        case let .rich(parts):
            guard let rich = richBatchAttributedString(parts) else { return nil }
            let plain = ClipboardHistoryBatch.richPlainText(parts)
            return .rich(rich, plain: plain)
        case nil:
            guard let first = list.first else { return nil }
            return plannedWrite(for: [first])
        }
    }

    /// Text and images interleaved in list order, as one attributed string:
    /// rich targets (Notes, Mail, TextEdit) paste everything together. Image
    /// attachments travel as PNG file wrappers, which RTFD serializes intact.
    /// A selected image whose stored payload is gone aborts the whole write
    /// (returns nil), keeping the same invariant as the single-entry path:
    /// stale content never silently vanishes from a paste after the user's
    /// clipboard was already overwritten.
    private static func richBatchAttributedString(_ parts: [ClipboardHistoryBatch.RichPart])
        -> NSAttributedString? {
        let result = NSMutableAttributedString()
        for part in parts {
            switch part {
            case let .text(text):
                result.append(NSAttributedString(string: text + "\n"))
            case let .image(name):
                guard let data = ClipboardImageStore.imageData(named: name) else { return nil }
                let wrapper = FileWrapper(regularFileWithContents: data)
                wrapper.preferredFilename = name
                let attachment = NSTextAttachment(fileWrapper: wrapper)
                result.append(NSAttributedString(attachment: attachment))
                result.append(NSAttributedString(string: "\n"))
            }
        }
        return result.length > 0 ? result : nil
    }

    /// A reused recent entry moves to the top of the recent ones, the way a
    /// fresh copy of the same content does, and a selection keeps the order
    /// it was pasted in. A pinned entry keeps its place: pinned entries hold
    /// an order set by hand and the first ⌘1 to ⌘9 shortcuts.
    private func touch(_ entryIDs: [UUID]) {
        var pasteOrder: [UUID: Int] = [:]
        for id in entryIDs where pasteOrder[id] == nil { pasteOrder[id] = pasteOrder.count }
        let now = Date()
        var didUpdate = false
        var pinned: [ClipboardHistoryEntry] = []
        var reused: [ClipboardHistoryEntry] = []
        var others: [ClipboardHistoryEntry] = []
        // One pass and one assignment for the whole batch: each element write
        // fires the entries observer, which a large selection copy must not
        // pay per item, and moving entries one at a time would be quadratic.
        for var entry in entries {
            let isReused = pasteOrder[entry.id] != nil
            if isReused {
                entry.copiedAt = now
                didUpdate = true
            }
            if entry.isPinned {
                pinned.append(entry)
            } else if isReused {
                reused.append(entry)
            } else {
                others.append(entry)
            }
        }
        guard didUpdate else { return }
        reused.sort { pasteOrder[$0.id, default: 0] < pasteOrder[$1.id, default: 0] }
        entries = pinned + reused + others
        save()
    }

    func togglePin(_ entry: ClipboardHistoryEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        var candidates = entries
        var updated = candidates.remove(at: index)
        if updated.isPinned {
            updated = ClipboardHistoryEditing.unpinned(updated)
        } else {
            updated.pinnedAt = Date()
        }
        candidates.insert(updated, at: 0)
        let retained = retainedEntries(candidates)
        guard retained.contains(where: { $0.id == entry.id }),
              ClipboardHistoryEditing.preservesPinnedEntries(from: entries, in: retained),
              !updated.isPinned || ClipboardHistoryEditing.pinnedEntriesFit(retained, byteLimit: encodedHistoryByteLimit)
        else { return }
        entries = retained
        save()
    }

    func createPinboard(named name: String, emoji: String? = nil,
                        assigningEntryID: UUID? = nil) -> ClipboardPinboard? {
        guard let name = ClipboardPinboard.name(from: name) else { return nil }
        let board = ClipboardPinboard(id: UUID(), name: name, emoji: emoji.flatMap(ClipboardPinboard.emoji(from:)))
        if let assigningEntryID {
            guard let index = entries.firstIndex(where: { $0.id == assigningEntryID }),
                  let updated = entriesAssigningPinboard(board.id, at: index),
                  storePinboards(pinboards + [board]) else { return nil }
            entries = updated
            save()
        } else {
            guard storePinboards(pinboards + [board]) else { return nil }
        }
        return board
    }

    func renamePinboard(_ id: UUID, to name: String, emoji: String? = nil) {
        guard let name = ClipboardPinboard.name(from: name),
              let index = pinboards.firstIndex(where: { $0.id == id }) else { return }
        var updated = pinboards
        updated[index].name = name
        updated[index].emoji = emoji.flatMap(ClipboardPinboard.emoji(from:))
        _ = storePinboards(updated)
    }

    func deletePinboard(_ id: UUID) {
        guard pinboards.contains(where: { $0.id == id }),
              storePinboards(pinboards.filter { $0.id != id }) else { return }
        entries = entries.map { entry in
            guard entry.pinboardID == id else { return entry }
            var unfiled = entry
            unfiled.pinboardID = nil
            return unfiled
        }
        if quickFilter.collection == .pinboard(id) {
            setQuickCollection(.pinned)
        }
        save()
    }

    func assignPinboard(_ id: UUID?, to entry: ClipboardHistoryEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }),
              !entries[index].isPinned || entries[index].pinboardID != id else { return }
        if let id, !pinboards.contains(where: { $0.id == id }) { return }
        guard let updated = entriesAssigningPinboard(id, at: index) else { return }
        entries = updated
        clearQuickBatchSelection()
        resetQuickSelection()
        save()
    }

    private func entriesAssigningPinboard(_ id: UUID?, at index: Int) -> [ClipboardHistoryEntry]? {
        var updated = entries
        var clip = updated[index]
        clip.pinboardID = id
        if clip.isPinned {
            updated[index] = clip
        } else {
            clip.pinnedAt = Date()
            updated.remove(at: index)
            updated.insert(clip, at: 0)
        }

        guard ClipboardHistoryEditing.pinnedEntriesFit(updated, byteLimit: encodedHistoryByteLimit) else {
            NSSound.beep()
            return nil
        }
        return updated
    }

    private func storePinboards(_ boards: [ClipboardPinboard]) -> Bool {
        guard let data = try? JSONEncoder().encode(boards) else { return false }
        UserDefaults.standard.set(data, forKey: DefaultsKey.clipboardPinboards)
        pinboards = boards
        return true
    }

    func remove(_ entry: ClipboardHistoryEntry) {
        entries.removeAll { $0.id == entry.id }
        var selected = quickBatchEntryIDs
        selected.remove(entry.id)
        quickBatchEntryIDs = selected
        save()
    }

    @discardableResult
    func updateText(_ entry: ClipboardHistoryEntry, to draft: String) -> Bool {
        guard entry.kind == .text,
              let text = ClipboardHistoryEditing.storableText(draft),
              let index = entries.firstIndex(where: { $0.id == entry.id })
        else { return false }
        if entries[index].text == text { return true }
        var candidates = entries
        candidates[index].text = text
        let retained = retainedEntries(candidates)
        guard let edited = retained.first(where: { $0.id == entry.id }),
              ClipboardHistoryEditing.preservesPinnedEntries(from: entries, in: retained),
              !edited.isPinned
                || ClipboardHistoryEditing.pinnedEntriesFit(retained, byteLimit: encodedHistoryByteLimit)
        else { return false }
        entries = retained
        save()
        return true
    }

    func renameEntry(_ id: UUID, to draft: String, completion: @escaping (Bool) -> Void) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            completion(false)
            return
        }
        let title = ClipboardHistoryEditing.clipTitle(draft)
        guard entries[index].customTitle != title else {
            completion(true)
            return
        }

        let snapshot = entries
        let stamp = entriesStamp
        let byteLimit = encodedHistoryByteLimit
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var updated = snapshot
            updated[index].customTitle = title
            let candidate = updated
            let fits = ClipboardHistoryEditing.entriesFit(candidate, byteLimit: byteLimit)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.entriesStamp == stamp, fits else {
                    completion(false)
                    return
                }
                self.entries = candidate
                self.save()
                completion(true)
            }
        }
    }

    /// Deletes only the unpinned entries the confirmation counted, as they
    /// were then, so a copy that lands while it is open survives, even one
    /// that copies a counted entry again, and the count shown is the count
    /// removed.
    func clearRecent(_ confirmed: [UUID: Date]) {
        entries.removeAll { !$0.isPinned && confirmed[$0.id] == $0.copiedAt }
        pruneQuickBatchSelection()
        save()
    }

    func canMove(_ entry: ClipboardHistoryEntry, _ direction: ClipboardHistoryMoveDirection) -> Bool {
        moveDestination(for: entry, direction) != nil
    }

    func move(_ entry: ClipboardHistoryEntry, _ direction: ClipboardHistoryMoveDirection) {
        guard let from = entries.firstIndex(where: { $0.id == entry.id }),
              let to = moveDestination(for: entry, direction)
        else { return }
        entries.swapAt(from, to)
        save()
    }

    var pinnedEntries: [ClipboardHistoryEntry] {
        entries.filter(\.isPinned)
    }

    var recentEntries: [ClipboardHistoryEntry] {
        entries.filter { !$0.isPinned }
    }

    /// What a "Clear unpinned" confirmation counts: each unpinned entry and
    /// when it was last copied.
    var recentEntriesSnapshot: [UUID: Date] {
        Dictionary(recentEntries.map { ($0.id, $0.copiedAt) }, uniquingKeysWith: { first, _ in first })
    }

    private var quickSearchSurface: ClipboardHistorySearchSurface {
        quickSearchSurface(matching: quickQuery, expanded: quickShelfSearchExpanded)
    }

    private func quickSearchSurface(matching query: String, expanded: Bool) -> ClipboardHistorySearchSurface {
        var filter = quickFilter
        // Keep the browsed collection so closing search restores it.
        if isQuickShelfSearchActive(matching: query, expanded: expanded) { filter.collection = .history }
        return filter.isActive ? .shelf(filter) : .quick
    }

    private func isQuickShelfSearchActive(matching query: String, expanded: Bool) -> Bool {
        quickLayout == .cards && (expanded || quickFilter.hasSearchCriteria
            || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var quickShelfSearchIsActive: Bool {
        isQuickShelfSearchActive(matching: quickQuery, expanded: quickShelfSearchExpanded)
    }

    var quickSearchIsActive: Bool {
        quickShelfSearchIsActive || quickFilter.isActive
            || !quickQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var filteredQuickEntries: [ClipboardHistoryEntry] {
        filteredEntries(matching: quickQuery, surface: quickSearchSurface)
    }

    var hasQuickSourceApps: Bool {
        entries.contains { $0.sourceBundleID != nil }
    }

    var quickSourceApps: [ClipboardHistorySourceApp] {
        if let cache = quickSourceAppsCache, cache.stamp == entriesStamp { return cache.apps }
        let apps = ClipboardHistorySourceApp.fromEntries(entries)
        quickSourceAppsCache = (entriesStamp, apps)
        return apps
    }

    var quickSourceSuggestions: [ClipboardHistorySourceApp] {
        guard !quickSourcePickerPresented, !quickTypePickerPresented, quickSourceBundleID == nil,
              !quickQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        return ClipboardHistorySourceApp.suggestions(in: quickSourceApps, for: quickQuery)
    }

    func setQuickSourceApp(_ bundleID: String?, completingQuery: Bool = false) {
        var filter = quickFilter
        filter.bundleID = bundleID
        if completingQuery { quickQuery = "" }
        setQuickFilter(filter)
    }

    func setQuickContentType(_ type: ClipboardShelfContentType?) {
        var filter = quickFilter
        filter.type = type
        setQuickFilter(filter)
    }

    func setQuickCollection(_ collection: ClipboardShelfCollection) {
        var filter = quickFilter
        filter.collection = collection
        setQuickFilter(filter)
    }

    private func setQuickFilter(_ filter: ClipboardShelfFilter) {
        guard filter != quickFilter else { return }
        cancelSearch(on: quickSearchSurface)
        quickSourcePickerPresented = false
        quickTypePickerPresented = false
        quickFilter = filter
        // A changed filter must not leave an invisible batch as Return's target.
        clearQuickBatchSelection()
        resetQuickSelection()
    }

    func browseQuickCollection(_ collection: ClipboardShelfCollection) {
        clearQuickShelfSearch()
        setQuickCollection(collection)
        if let first = filteredQuickEntries.first { selectQuickEntry(first) }
    }

    func beginQuickShelfSearch() {
        quickShelfSearchExpanded = true
        resetQuickSelection()
    }

    func clearQuickShelfSearch() {
        quickQuery = ""
        setQuickFilter(ClipboardShelfFilter(collection: quickFilter.collection))
        quickSourcePickerPresented = false
        quickTypePickerPresented = false
        quickShelfSearchExpanded = false
    }

    private func dismissQuickShelfSearch() -> Bool {
        guard quickLayout == .cards else { return false }
        if quickSourcePickerPresented || quickTypePickerPresented {
            quickSourcePickerPresented = false
            quickTypePickerPresented = false
            return true
        }
        guard quickShelfSearchExpanded || !quickQuery.isEmpty
                || quickSourceBundleID != nil || quickFilter.type != nil else { return false }
        clearQuickShelfSearch()
        return true
    }

    func selectQuickEntry(_ entry: ClipboardHistoryEntry) {
        guard filteredQuickEntries.contains(where: { $0.id == entry.id }) else { return }
        if !quickBatchEntryIDs.contains(entry.id) { clearQuickBatchSelection() }
        if quickSelectionID != entry.id { quickSelectionID = entry.id }
        if !quickSelectionIsVisible { quickSelectionIsVisible = true }
    }

    var selectedQuickEntryID: UUID? {
        selectedQuickEntry?.id
    }

    var quickBatchCount: Int {
        quickBatchEntries.count
    }

    var selectedQuickEntry: ClipboardHistoryEntry? {
        let matches = filteredQuickEntries
        return matches.first { $0.id == quickSelectionID } ?? matches.first
    }

    func isQuickBatchSelected(_ entry: ClipboardHistoryEntry) -> Bool {
        quickBatchEntryIDs.contains(entry.id)
    }

    func toggleQuickBatchSelection(_ entry: ClipboardHistoryEntry) {
        quickSelectionID = entry.id
        var selected = quickBatchEntryIDs
        if selected.contains(entry.id) {
            selected.remove(entry.id)
        } else {
            selected.insert(entry.id)
        }
        quickBatchEntryIDs = selected
    }

    /// Finder-style shift-click: selects everything between the last row the
    /// user touched and the clicked one.
    func extendQuickBatchSelection(to entry: ClipboardHistoryEntry) {
        let matches = filteredQuickEntries
        guard let target = matches.firstIndex(where: { $0.id == entry.id }) else { return }
        let anchor = selectedQuickIndex(in: matches)
        let ids = ClipboardHistoryBatch.rangeSelectionIDs(allIDs: matches.map(\.id),
                                                          anchor: anchor,
                                                          target: target)
        quickBatchEntryIDs = quickBatchEntryIDs.union(ids)
        quickSelectionID = entry.id
        quickSelectionIsVisible = true
    }

    /// Selects every visible result, so "search, select all, copy" works.
    func selectAllQuickEntries() {
        let visible = filteredQuickEntries.map(\.id)
        guard !visible.isEmpty else { return }
        quickBatchEntryIDs = quickBatchEntryIDs.union(visible)
    }

    func toggleSelectedQuickEntryBatchSelection() {
        guard let entry = selectedQuickEntry else { return }
        toggleQuickBatchSelection(entry)
    }

    func clearQuickBatchSelection() {
        quickBatchEntryIDs = []
    }

    /// Bumped by the `entries` didSet; lets the search cache below notice any
    /// mutation without every mutating site having to remember it.
    private var entriesStamp = 0
    private var filterCache: [ClipboardHistorySearchSurface: ClipboardHistorySearchResults] = [:]
    private var searchCache = ClipboardHistorySearchCache()
    private var quickSourceAppsCache: (stamp: Int, apps: [ClipboardHistorySourceApp])?
    private var deferredSearchWork: [ClipboardHistorySearchSurface: Task<Void, Never>] = [:]

    func cancelSearch(on surface: ClipboardHistorySearchSurface) {
        deferredSearchWork.removeValue(forKey: surface)?.cancel()
        filterCache[surface] = nil
    }

    func filteredEntries(matching query: String, surface: ClipboardHistorySearchSurface = .quick,
                         onDeferredResults: (() -> Void)? = nil) -> [ClipboardHistoryEntry] {
        // One ranking pass over a large history of long texts costs real
        // time, and SwiftUI asks for the filtered list many times per
        // render. The last result is reused until the query, the language
        // or the history itself changes.
        let imageLabel = FeatureStrings.clipboard(L10n.shared.language).imageEntryLabel
        if let cache = filterCache[surface], cache.query == query,
           cache.stamp == entriesStamp, cache.imageLabel == imageLabel {
            return cache.result
        }
        deferredSearchWork.removeValue(forKey: surface)?.cancel()
        guard !entries.isEmpty else {
            searchCache.clear()
            filterCache[surface] = (query, entriesStamp, imageLabel, [])
            return []
        }
        let scopedEntries = surface.scopedEntries(from: entries)
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedQuery.isEmpty {
            let result = scopedEntries ?? entries
            filterCache[surface] = (query, entriesStamp, imageLabel, result)
            return result
        }
        let allCandidates = searchCache.candidates(for: entries, stamp: entriesStamp, imageLabel: imageLabel)
        let candidates = scopedEntries.map { scoped in
            let ids = Set(scoped.map(\.id))
            return allCandidates.filter { ids.contains(entries[$0.index].id) }
        } ?? allCandidates
        let ranked = ClipboardHistorySearch.rankedIndexes(candidates: candidates, matching: query)
        let result = ranked.compactMap { entries.indices.contains($0) ? entries[$0] : nil }
        filterCache[surface] = (query, entriesStamp, imageLabel, result)
        scheduleDeferredSearch(candidates: candidates,
                               indexedRanking: ranked,
                               query: query,
                               imageLabel: imageLabel,
                               stamp: entriesStamp, surface: surface, onDeferredResults: onDeferredResults)
        return result
    }

    /// Scores complete documents off-main so suffix-only and already visible
    /// matches both settle in the same order as a full-text search.
    private func scheduleDeferredSearch(candidates: [ClipboardHistorySearchCandidate],
                                        indexedRanking: [Int], query: String, imageLabel: String,
                                        stamp: Int, surface: ClipboardHistorySearchSurface,
                                        onDeferredResults: (() -> Void)?) {
        guard candidates.contains(where: \.isIndexTruncated) else { return }
        let snapshot = entries
        deferredSearchWork[surface] = Task.detached(priority: .utility) { [weak self] in
            do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
            let complete = ClipboardHistorySearch.rankedIndexes(candidates: candidates, matching: query,
                completeText: { snapshot[$0].searchableText(imageLabel: imageLabel) },
                isCancelled: { Task.isCancelled })
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, !Task.isCancelled, self.entriesStamp == stamp,
                      let cache = self.filterCache[surface], cache.query == query, cache.imageLabel == imageLabel
                else { return }
                self.deferredSearchWork[surface] = nil
                guard complete != indexedRanking else { return }
                self.filterCache[surface] = (query, stamp, imageLabel, complete.map { self.entries[$0] })
                self.objectWillChange.send()
                onDeferredResults?()
            }
        }
    }

    func copyQuickEntry(at index: Int) {
        let matches = filteredQuickEntries
        guard matches.indices.contains(index) else { return }
        copyQuickEntry(matches[index])
    }

    func copySelectedQuickEntry() {
        let selectedEntries = quickEntriesForPrimaryAction()
        guard !selectedEntries.isEmpty else { return }
        if selectedEntries.count == 1 {
            copyQuickEntry(selectedEntries[0])
        } else {
            copyQuickEntries(selectedEntries)
        }
    }

    func copySelectedQuickEntryOnly() {
        let selectedEntries = quickEntriesForPrimaryAction()
        guard !selectedEntries.isEmpty else { return }
        if selectedEntries.count == 1 {
            copyOnlyQuickEntry(selectedEntries[0])
        } else {
            copyOnlyQuickEntries(selectedEntries)
        }
    }

    func togglePinSelectedQuickEntry() {
        guard let entry = selectedQuickEntry else { return }
        togglePin(entry)
    }

    func removeSelectedQuickEntries() {
        let selectedEntries = quickEntriesForPrimaryAction()
        guard !selectedEntries.isEmpty else { return }
        let idsToRemove = Set(selectedEntries.map(\.id))
        let position = selectedQuickIndex(in: filteredQuickEntries)
        entries.removeAll { idsToRemove.contains($0.id) }
        var selected = quickBatchEntryIDs
        selected.subtract(idsToRemove)
        quickBatchEntryIDs = selected
        // The highlight stays where the removed entry was.
        let remaining = filteredQuickEntries
        quickSelectionID = remaining.isEmpty ? nil : remaining[min(position, remaining.count - 1)].id
        save()
    }

    /// Where the pointer sat when the keyboard last moved the selection. Rows
    /// scrolling under a still pointer report hover, and hover would otherwise
    /// take the preview back from the row the arrow keys chose.
    private(set) var keyboardSelectionPointer: NSPoint?

    func moveQuickSelection(_ delta: Int) {
        // Out of the way while the keys drive, back at the first real move.
        NSCursor.setHiddenUntilMouseMoves(true)
        keyboardSelectionPointer = NSEvent.mouseLocation
        let matches = filteredQuickEntries
        guard !matches.isEmpty else {
            quickSelectionID = nil
            quickSelectionIsVisible = false
            return
        }
        let current = selectedQuickIndex(in: matches)
        let index = quickSelectionIsVisible ? min(max(current + delta, 0), matches.count - 1) : current
        quickSelectionID = matches[index].id
        quickSelectionIsVisible = true
    }

    func copyQuickEntry(_ entry: ClipboardHistoryEntry) {
        copyQuickEntries([entry])
    }

    func pastePlainTextQuickEntry(_ entry: ClipboardHistoryEntry) {
        guard let current = entries.first(where: { $0.id == entry.id }),
              let plainText = current.plainTextForPaste else { return }
        copyQuickEntries([current], plainText: current.kind == .text ? nil : plainText)
    }

    func addToPasteStack(_ entry: ClipboardHistoryEntry) {
        guard isRunning, quickLayout == .cards,
              !UserDefaults.standard.bool(forKey: DefaultsKey.clipboardShelfPrivacyMode) else { return }
        let visible = filteredQuickEntries
        guard visible.contains(where: { $0.id == entry.id }) else { return }
        let ids = quickBatchEntryIDs.contains(entry.id)
            ? visible.filter { quickBatchEntryIDs.contains($0.id) }.map(\.id)
            : [entry.id]
        pasteStack.withLock { $0.append(ids) }
        syncPasteStackStatus()
    }

    func clearPasteStack() {
        pasteStack.withLock { $0.clear() }
        syncPasteStackStatus()
    }

    func skipNextPasteStackEntry() {
        pasteStack.withLock { $0.removeFirst() }
        syncPasteStackStatus()
    }

    var canPasteNextFromStack: Bool {
        guard isRunning, !copyInFlight, !pasteStackStatus.hasPendingPaste,
              quickLayout == .cards, panel?.isVisible == true, !shelfIsClosing,
              !quickShelfPrivacyEnabled, let target = pasteTargetApp, !target.isTerminated else { return false }
        return ClipboardHistoryPasteTarget.acceptsSyntheticPaste(bundleID: target.bundleIdentifier)
    }

    func pasteNextFromStack() {
        guard canPasteNextFromStack, let request = pasteStack.withLock({ $0.beginPaste() }) else { return }
        syncPasteStackStatus()
        guard let entry = entries.first(where: { $0.id == request.entryID }) else {
            prunePasteStack()
            return
        }
        copyQuickEntries([entry], stackRequest: request)
    }

    private func prunePasteStack() {
        guard pasteStackCount > 0 else { return }
        let validIDs = Set(entries.map(\.id))
        pasteStack.withLock { $0.prune(keeping: validIDs) }
        syncPasteStackStatus()
    }

    private func finishPasteStackRequest(_ request: ClipboardPasteStack.Request?) {
        guard let request else { return }
        pasteStack.withLock { $0.finishPaste(request) }
        syncPasteStackStatus()
    }

    private func syncPasteStackStatus() {
        let status = pasteStack.withLock { $0.status }
        if pasteStackStatus != status { pasteStackStatus = status }
    }

    private func shelfStackWriteGuard(for request: ClipboardPasteStack.Request?, presentation: UUID) -> () -> Bool {
        let session = shelfPasteSession
        let stack = pasteStack
        return {
            guard !UserDefaults.standard.bool(forKey: DefaultsKey.clipboardShelfPrivacyMode) else { return false }
            return session.withLock { current in
                guard current == presentation else { return false }
                guard let request else { return true }
                return stack.withLock { $0.isPending(request) }
            }
        }
    }

    func copyQuickEntries(_ selectedEntries: [ClipboardHistoryEntry], plainText: String? = nil,
                          stackRequest: ClipboardPasteStack.Request? = nil) {
        let target = pasteTargetApp
        let presentation = quickWindowPresentationID
        let isShelf = quickLayout == .cards && panel?.isVisible == true
        guard stackRequest == nil || (target != nil && isShelf) else {
            finishPasteStackRequest(stackRequest)
            return
        }
        performQuickCopy(selectedEntries, plainText: plainText, stackRequest: stackRequest) { [weak self] changeCount in
            guard let self, let changeCount else { return }
            if isShelf {
                self.pasteIntoShelfTarget(target, presentation: presentation, changeCount: changeCount,
                                          stackRequest: stackRequest)
            } else {
                self.pasteIntoPreviousApp(target, presentation: presentation, changeCount: changeCount)
            }
        }
    }

    private func performQuickCopy(_ selectedEntries: [ClipboardHistoryEntry], plainText: String? = nil,
                                  stackRequest: ClipboardPasteStack.Request? = nil,
                                  completion: @escaping (Int?) -> Void) {
        guard !shelfIsClosing, !quickShelfPrivacyEnabled, !copyInFlight else {
            finishPasteStackRequest(stackRequest)
            return
        }
        let shelfPresentation = quickLayout == .cards && panel?.isVisible == true ? quickWindowPresentationID : nil
        let expectedChangeCount = shelfPresentation.map { _ in lastChangeCount }
        let canStartWrite = shelfPresentation.map { shelfStackWriteGuard(for: stackRequest, presentation: $0) }
        pasteTargetApp = nil
        var closed = false
        var writtenChangeCount: Int?
        func finishWhenReady() {
            if closed, let writtenChangeCount { completion(writtenChangeCount) }
        }
        hideHistoryWindow {
            closed = true
            finishWhenReady()
        }
        copyEntries(selectedEntries, plainText: plainText, expectedChangeCount: expectedChangeCount,
                    canStartWrite: canStartWrite) { changeCount in
            guard let changeCount else {
                self.finishPasteStackRequest(stackRequest)
                NSSound.beep()
                completion(nil)
                return
            }
            writtenChangeCount = changeCount
            finishWhenReady()
        }
    }

    func editImage(_ entry: ClipboardHistoryEntry) {
        guard entry.kind == .image, AppFeature.screenshot.isAvailable,
              let directory = ClipboardImageStore.directory else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let capture = autoreleasepool {
                ClipboardHistoryImageSupport.editorImage(for: entry, directory: directory)
                    .flatMap { ScreenshotService.imageCapture(from: $0) }
            }
            DispatchQueue.main.async {
                guard AppFeature.screenshot.isAvailable else { return }
                guard let capture else {
                    NSSound.beep()
                    return
                }
                self.hideHistoryWindow()
                (NSApp.delegate as? AppDelegate)?.closePopover()
                NotchService.shared.perform {
                    ScreenshotService.shared.openEditor(with: capture)
                }
            }
        }
    }

    func copyOnlyQuickEntry(_ entry: ClipboardHistoryEntry) {
        copyOnlyQuickEntries([entry])
    }

    func copyOnlyQuickEntries(_ selectedEntries: [ClipboardHistoryEntry]) {
        performQuickCopy(selectedEntries) { _ in }
    }

    private func start() {
        guard timer == nil else {
            isRunning = true
            return
        }
        let timer = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            self?.captureIfChanged()
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        let retentionTimer = Timer(timeInterval: 3_600, repeats: true) { [weak self] _ in
            self?.trimToLimit()
        }
        retentionTimer.tolerance = 600
        RunLoop.main.add(retentionTimer, forMode: .common)
        self.retentionTimer = retentionTimer
        isRunning = true
        ClipboardIgnoredApps.shared.setHistoryRunning(true)
        captureState.restart()
        captureIfChanged()
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        retentionTimer?.invalidate()
        retentionTimer = nil
        isRunning = false
        ClipboardIgnoredApps.shared.setHistoryRunning(false)
        captureState.invalidate()
        pendingRestore = nil
        clearPasteStack()
        // Otherwise the last known copy keeps showing in the menu bar preview
        // for the moment between history starting to watch again and the
        // baseline check actually answering, instead of going blank right
        // away like the rest of the feature does while stopped.
        latestPasteboardEntry = nil
    }

    /// What the background pasteboard read hands back to the main thread.
    private enum CapturedContent {
        case transient
        case files([String])
        case image((data: Data, width: Int, height: Int), containsSensitiveText: Bool = false)
        case text(String, original: String? = nil)
    }

    private func captureIfChanged(historyPanelClosing: Bool = false) {
        guard isRunning, let generation = captureState.begin() else { return }
        // On start (including stop/start during a blocked read), establish a
        // fresh baseline before capturing. Old completions cannot consume it.
        let baseline = captureState.needsBaseline
        let sinceChangeCount = lastChangeCount
        let includeImagesFiles = UserDefaults.standard.bool(
            forKey: DefaultsKey.clipboardHistoryIncludeImagesFiles)
        let ignoreTransient = UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryIgnoreTransient)
        // Taken before the read, which may answer only after the panel took
        // the keys: a copy made before it opened came from the app behind.
        // A closing panel counts as holding them, since the click outside
        // that closes it may already have taken them away.
        let historyPanelIsKey = historyPanelClosing || panel?.isKeyWindow == true
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { isExpired
            -> (changeCount: Int, content: CapturedContent?, declaredSource: String?, remote: Bool)? in
            let changeCount = NSPasteboard.general.changeCount
            guard !isExpired() else { return nil }
            // Read during a baseline too, not only on a detected change: a
            // fresh baseline (history starting to watch again, at launch or
            // the feature toggled back on) is exactly when latestPasteboardEntry
            // is most likely wrong — stale from before a toggle-off, or still
            // nil right after launch even though the last real copy is still
            // sitting there. Matched against the saved entries below.
            let content: CapturedContent? = (baseline || changeCount != sinceChangeCount)
                ? Self.readPasteboard(includeImagesFiles: includeImagesFiles, ignoreTransient: ignoreTransient)
                : nil
            return (changeCount, content,
                    content == nil ? nil : NSPasteboard.general.string(forType: .source),
                    content != nil && NSPasteboard.general.types?.contains(.remoteClipboard) == true)
        }, then: { [weak self] result in
            guard let self else { return }
            guard let result else {
                // A deadline invalidates immediately, not at the next poll.
                // The actual in-flight slot is held until didFinish below.
                self.captureState.expire(generation)
                return
            }
            guard self.isRunning, self.captureState.accepts(generation) else { return }
            let content: CapturedContent? = result.content.flatMap { content in
                if case .image(_, true) = content,
                   UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryFilterSensitiveText) {
                    return nil
                }
                // History writes plain text. After a restart or a temporary paste,
                // the same cells can come back without their spreadsheet formats.
                if case let .text(_, original?) = content,
                   self.entries.contains(where: { $0.kind == .text && $0.text == original }) {
                    return .text(original)
                }
                return content
            }
            if baseline {
                self.lastChangeCount = max(self.lastChangeCount, result.changeCount)
                self.captureState.didBaseline()
                // A match means the current clipboard content is a real,
                // previously captured entry; no match (nothing recorded it,
                // or it was copied while history was off) leaves the preview
                // blank rather than guessing.
                self.latestPasteboardEntry = content.flatMap(self.matchingEntry)
                return
            }
            // Preserve exclusion over the whole time since the previous
            // accepted check, including any read that expired in between.
            let source = ClipboardIgnoredApps.shared.sourceSinceLastCheck(
                declared: result.declaredSource, remote: result.remote,
                historyPanelIsKey: historyPanelIsKey, historyPanelClosing: historyPanelClosing)
            guard let accepted = ClipboardHistoryChangeCount.accepted(
                read: result.changeCount, since: sinceChangeCount, last: self.lastChangeCount
            ) else { return }
            self.lastChangeCount = accepted
            // A restarted pasteboard server cannot finish an old restore.
            let advanced = result.changeCount > sinceChangeCount
            let previous = advanced ? self.latestPasteboardEntry : nil
            let pending = advanced ? self.pendingRestore : nil
            self.pendingRestore = nil
            // The pasteboard changed to something this check is about to
            // decide not to record (an ignored app, a concealed/secret copy,
            // or an image with the images toggle off): the menu bar preview
            // must not keep advertising the previous entry as still current.
            // A recording path below sets this back.
            self.latestPasteboardEntry = nil
            if case .transient? = content {
                // A temporary write can span several polls or replacements.
                // Keep the first deadline instead of extending it indefinitely.
                self.pendingRestore = previous.map { (previous: $0, at: Date()) } ?? pending
                return
            }
            guard !source.excluded, let content else { return }
            // A copy out of the history's own panel, such as text selected in
            // the preview, is of an entry already there, and its app stays.
            let keepsSource = source.fromHistoryPanel
            if let pending, let restored = self.matchingEntry(for: content),
               restored.id == pending.previous.id,
               ClipboardHistoryPasteRestore.isWithinWindow(capturedAt: pending.at, now: Date()) {
                // A restored entry still faces today's capture preferences.
                if case .text(let raw, _) = content {
                    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, raw.count <= ClipboardHistoryEditing.maxCharacters,
                          !(UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryFilterSensitiveText)
                            && self.looksSensitive(text)) else { return }
                }
                self.touch([restored.id])
                self.latestPasteboardEntry = self.entries.first { $0.id == restored.id }
                return
            }
            switch content {
            case .transient: break
            case .files(let paths): self.promoteFiles(paths, source: source.bundleID, keepsSource: keepsSource)
            case .image(let image, _): self.promoteImage(image, source: source.bundleID, keepsSource: keepsSource)
            case .text(let text, _): self.promote(text, source: source.bundleID, keepsSource: keepsSource)
            }
        }, didFinish: { [weak self] _ in
            self?.captureState.finish()
        })
    }

    /// The saved entry, if any, whose content is exactly what was just read
    /// off the pasteboard — the same field comparisons promote/promoteImage/
    /// promoteFiles use to recognize a re-copy of something already saved.
    private func matchingEntry(for content: CapturedContent) -> ClipboardHistoryEntry? {
        switch content {
        case .transient: return nil
        case .text(let text, _):
            return entries.first(where: { $0.kind == .text && $0.text == text })
        case .image(let image, _):
            let hash = Self.sha256Hex(image.data)
            return entries.first(where: { $0.kind == .image && $0.imageHash == hash })
        case .files(let paths):
            return entries.first(where: { $0.kind == .files && $0.filePaths == paths })
        }
    }

    /// Runs on the shared pasteboard lane: everything in here may block behind
    /// the pasteboard server, which is exactly why it stays off the main thread.
    private static func readPasteboard(includeImagesFiles: Bool,
                                       ignoreTransient: Bool) -> CapturedContent? {
        let pasteboard = NSPasteboard.general
        // An app can mark what it puts on the pasteboard as a secret, which is
        // what the apps that keep passwords do when they hand one over. Said
        // that plainly by the app itself, it is taken at its word and the
        // content is never even read, whatever the other options say.
        // By default, temporary markings also leave the payload unread.
        let types = pasteboard.types ?? []
        let names = types.map(\.rawValue)
        if ClipboardHistorySensitiveText.isConcealed(names) { return nil }
        if ignoreTransient, ClipboardHistorySensitiveText.isTransient(names) { return .transient }
        // Files first: a Finder copy also carries name strings, and a browser
        // image copy also carries URL text, so richer content wins over its
        // own textual fallbacks.
        if includeImagesFiles, let paths = copiedFilePaths(from: pasteboard) {
            if ClipboardHistoryCapturePolicy.isCopiedScreenshot(
                paths, in: ScreenshotSupport.copiedFilesDirectory()) {
                guard let image = copiedPNGImage(from: pasteboard) else { return nil }
                return .image(image)
            }
            return .files(paths)
        }
        let cells = ClipboardHistoryPasteboardText.cellText(from: pasteboard, types: types)
        if let cells, cells.count <= ClipboardHistoryEditing.maxCharacters {
            return .text(cells)
        }
        if includeImagesFiles, let image = copiedPNGImage(from: pasteboard) {
            // Oversized cells may still have a usable preview. Apply the user's
            // current sensitive-text preference when the read is delivered.
            let sensitive = cells.map {
                ClipboardHistorySensitiveText.looksSensitive($0.trimmingCharacters(in: .whitespacesAndNewlines))
            } ?? false
            return .image(image, containsSensitiveText: sensitive)
        }
        guard cells == nil else { return nil }
        let plainText = pasteboard.string(forType: .string)
        guard let text = ClipboardHistoryPasteboardText.preferredText(
            webURLString: webURLString(from: pasteboard),
            plainText: plainText
        ) else { return nil }
        let hasURL = types.contains(.URL) || types.contains(NSPasteboard.PasteboardType("NSURLPboardType"))
        return .text(text, original: !hasURL && plainText != text ? plainText : nil)
    }

    private static let maxCopiedFiles = 100
    private static let maxImageBytes = 16 * 1024 * 1024
    private static let maxRawImageBytes = 64 * 1024 * 1024

    private static func copiedFilePaths(from pasteboard: NSPasteboard) -> [String]? {
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                                options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty,
              urls.count <= maxCopiedFiles
        else { return nil }
        return urls.map { $0.standardizedFileURL.path }
    }

    private static func copiedPNGImage(from pasteboard: NSPasteboard)
        -> (data: Data, width: Int, height: Int)? {
        let png = pasteboard.data(forType: .png)
        guard let source = png ?? pasteboard.data(forType: .tiff),
              source.count <= (png == nil ? maxRawImageBytes : maxImageBytes),
              let rep = NSBitmapImageRep(data: source),
              rep.pixelsWide > 0, rep.pixelsHigh > 0
        else { return nil }
        let data: Data
        if let png {
            data = png
        } else if let converted = rep.representation(using: .png, properties: [:]) {
            data = converted
        } else {
            return nil
        }
        guard data.count <= maxImageBytes else { return nil }
        return (data, rep.pixelsWide, rep.pixelsHigh)
    }

    private func promoteImage(_ image: (data: Data, width: Int, height: Int), source: String?,
                              keepsSource: Bool) {
        let hash = Self.sha256Hex(image.data)
        if let existing = entries.first(where: { $0.kind == .image && $0.imageHash == hash }) {
            commitPromoted(existing, source: keepsSource ? existing.sourceBundleID : source) { $0.id == existing.id }
            return
        }
        guard let name = ClipboardImageStore.store(image.data) else { return }
        let entry = ClipboardHistoryEntry(text: "",
                                          kind: .image,
                                          imageFile: name,
                                          imageHash: hash,
                                          imageWidth: image.width,
                                          imageHeight: image.height)
        commitPromoted(entry, source: source) { _ in false }
    }

    private func promoteFiles(_ paths: [String], source: String?, keepsSource: Bool) {
        let matches: (ClipboardHistoryEntry) -> Bool = { $0.kind == .files && $0.filePaths == paths }
        let existing = entries.first(where: matches)
        let entry = existing ?? ClipboardHistoryEntry(text: "", kind: .files, filePaths: paths)
        let source = keepsSource && existing != nil ? entry.sourceBundleID : source
        commitPromoted(entry, source: source, replacing: matches)
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func webURLString(from pasteboard: NSPasteboard) -> String? {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]
        if let url = urls?.first(where: { isWebURL($0) }) {
            return url.absoluteString
        }
        for type in [NSPasteboard.PasteboardType("public.url"),
                     NSPasteboard.PasteboardType("NSURLPboardType")] {
            if let value = pasteboard.string(forType: type),
               let url = URL(string: value),
               isWebURL(url) {
                return url.absoluteString
            }
        }
        return nil
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && url.host != nil
    }

    private func promote(_ text: String, source: String?, keepsSource: Bool) {
        guard text.count <= ClipboardHistoryEditing.maxCharacters else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryFilterSensitiveText),
           looksSensitive(trimmed) {
            return
        }

        let matches: (ClipboardHistoryEntry) -> Bool = { $0.kind == .text && $0.text == text }
        let existing = entries.first(where: matches)
        let entry = existing ?? ClipboardHistoryEntry(text: text)
        let source = keepsSource && existing != nil ? entry.sourceBundleID : source
        commitPromoted(entry, source: source, replacing: matches)
    }

    func trimToLimit() {
        let retained = retainedEntries(entries)
        guard retained != entries else { return }
        entries = retained
        save()
    }

    private func retainedEntries(_ candidates: [ClipboardHistoryEntry]) -> [ClipboardHistoryEntry] {
        let limit = Defaults.sanitizedClipboardHistoryLimit(
            UserDefaults.standard.integer(forKey: DefaultsKey.clipboardHistoryLimit)
        )
        let retentionDays = Defaults.sanitizedClipboardHistoryRetentionDays(
            UserDefaults.standard.integer(forKey: DefaultsKey.clipboardHistoryRetentionDays)
        )
        return ClipboardHistoryEditing.retainedEntries(candidates,
                                                       recentLimit: limit,
                                                       retentionDays: retentionDays,
                                                       ageExemptIDs: Set([editingEntryID].compactMap { $0 }))
    }

    /// The saved file drops whatever it cannot hold, pinned items included, so
    /// a pin or an edit that would push them past it is refused instead.
    private var encodedHistoryByteLimit: Int { ClipboardHistoryEditing.maxEncodedHistoryBytes }

    private func commitPromoted(_ entry: ClipboardHistoryEntry, source: String?,
                                replacing matches: (ClipboardHistoryEntry) -> Bool) {
        var promoted = entry
        promoted.copiedAt = Date()
        promoted.sourceBundleID = source
        let candidates = [promoted] + entries.filter { !matches($0) }
        let retained = retainedEntries(candidates)
        // Publish the new order once so observers see the clip present
        // throughout a re-copy unless retention actually removes it.
        entries = retained
        latestPasteboardEntry = retained.first { $0.id == promoted.id }
        capturedEntry.send(promoted)
        save()
    }

    private func normalizeEntryOrder() {
        let pinned = entries.filter(\.isPinned)
        let recent = entries.filter { !$0.isPinned }
        entries = pinned + recent
    }

    private func moveDestination(for entry: ClipboardHistoryEntry,
                                 _ direction: ClipboardHistoryMoveDirection) -> Int? {
        let groupIndices = entries.indices.filter { entries[$0].isPinned == entry.isPinned }
        guard let groupPosition = groupIndices.firstIndex(where: { entries[$0].id == entry.id }) else {
            return nil
        }
        switch direction {
        case .up:
            guard groupPosition > groupIndices.startIndex else { return nil }
            return groupIndices[groupIndices.index(before: groupPosition)]
        case .down:
            let next = groupIndices.index(after: groupPosition)
            guard next < groupIndices.endIndex else { return nil }
            return groupIndices[next]
        }
    }

    private func looksSensitive(_ text: String) -> Bool {
        ClipboardHistorySensitiveText.looksSensitive(text)
    }

    /// The history file. Entries used to live as one blob inside UserDefaults,
    /// but the preferences plist is rewritten whole on every copy and macOS
    /// pushes back past a few megabytes, which a large history of long texts
    /// can reach. Without a resolvable home the blob stays in UserDefaults.
    private static var storeURL: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("ClipboardHistory.json")
    }

    private static func storedHistoryData(at url: URL) -> Data? {
        guard let values = try? url.resourceValues(
            forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true,
              values.isSymbolicLink != true,
              ClipboardHistoryEditing.canLoadEncodedHistory(byteCount: values.fileSize),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              ClipboardHistoryEditing.canLoadEncodedHistory(byteCount: data.count)
        else { return nil }
        return data
    }

    private func load() {
        let fileData = Self.storeURL.flatMap { Self.storedHistoryData(at: $0) }
        var data = fileData
        if data == nil,
           let legacy = UserDefaults.standard.data(forKey: DefaultsKey.clipboardHistoryEntries) {
            data = legacy
            migrateLegacyBlob = Self.storeURL != nil
        }
        guard let data,
              ClipboardHistoryEditing.canLoadEncodedHistory(byteCount: data.count),
              let decoded = try? JSONDecoder().decode([ClipboardHistoryEntry].self, from: data)
        else { return }
        if fileData != nil,
           UserDefaults.standard.object(forKey: DefaultsKey.clipboardHistoryEntries) != nil {
            // The file decoded and is the durable source. A legacy blob still
            // around (a kill inside the migration window, or a downgrade
            // round trip) would sit in the preferences plist forever.
            UserDefaults.standard.removeObject(forKey: DefaultsKey.clipboardHistoryEntries)
        }
        let validBoards = Set(pinboards.map(\.id))
        entries = ClipboardHistoryEntry.restoringUniqueIDs(decoded).map { entry in
            guard let id = entry.pinboardID, !validBoards.contains(id) else { return entry }
            var unfiled = entry
            unfiled.pinboardID = nil
            return unfiled
        }
        normalizeEntryOrder()
        trimToLimit()
        // latestPasteboardEntry is deliberately left nil here rather than
        // seeded from recentEntries.first: entries just came off disk and
        // nothing has checked them against the pasteboard's actual content
        // yet, so a blind seed could easily be wrong (nothing was copied
        // since the last launch, or the top saved entry isn't the one that
        // was on the clipboard when this quit). start() triggers the first
        // captureIfChanged() right after, whose baseline branch matches the
        // pasteboard's real content against entries and sets this correctly
        // — or leaves it nil when nothing matches.
        // Sweep image files that lost their entry (crash between write and save).
        ClipboardImageStore.cleanup(keeping: Set(entries.compactMap(\.imageFile)),
                                    filePaths: Set(entries.flatMap(\.filePaths)))
        // A history read from the legacy blob migrates right away instead of
        // waiting for the next copy: launching once is enough to leave
        // UserDefaults behind.
        if migrateLegacyBlob {
            save()
        }
    }

    /// Coalesces the saves of one mutation cycle into a single persist.
    private func save() {
        persistenceGeneration &+= 1
        guard !persistScheduled else { return }
        persistScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.persistScheduled = false
            self.persist()
        }
    }

    private func persist() {
        let snapshot = entries
        let generation = persistenceGeneration
        let retireLegacyBlob = migrateLegacyBlob
        Self.persistQueue.async { [weak self] in
            guard let encoded = ClipboardHistoryEditing.encodedHistory(snapshot) else { return }
            let data = encoded.data
            // The PNG sweep waits for the JSON to land and runs back on the
            // main thread against the list as it is then. Sweeping first
            // could strand an entry whose PNG died if the process fell in
            // between; the reverse at worst leaves an orphaned PNG that the
            // launch sweep heals. The main thread also keeps it from racing
            // a just-stored PNG whose entry has not landed in the list yet.
            func finishPersist() {
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.persistenceGeneration == generation,
                       encoded.entries != snapshot {
                        self.entries = encoded.entries
                    }
                    ClipboardImageStore.cleanup(keeping: Set(self.entries.compactMap(\.imageFile)),
                                                filePaths: Set(self.entries.flatMap(\.filePaths)))
                }
            }
            guard let url = Self.storeURL else {
                UserDefaults.standard.set(data, forKey: DefaultsKey.clipboardHistoryEntries)
                finishPersist()
                return
            }
            PrivateFileStore.createDirectory(at: url.deletingLastPathComponent())
            // Only a write that really landed retires the legacy blob, so a
            // failed save leaves the history readable from somewhere.
            guard PrivateFileStore.write(data, to: url) else { return }
            finishPersist()
            if retireLegacyBlob {
                UserDefaults.standard.removeObject(forKey: DefaultsKey.clipboardHistoryEntries)
                DispatchQueue.main.async { self?.migrateLegacyBlob = false }
            }
        }
    }

    /// Runs any deferred persist right now and waits for the write to land.
    /// Quit must not race the async pipeline: the last mutation of a session
    /// (often a privacy minded Clear) has to be durable before the process
    /// dies.
    func flushBeforeTermination() {
        if persistScheduled {
            persistScheduled = false
            persist()
        }
        Self.persistQueue.sync {}
    }

    // MARK: - Shortcut

    func syncHotkey() {
        let wanted = UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryEnabled)
            && UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryShortcutEnabled)
        wanted ? registerHotkey() : unregisterHotkey()
    }

    private func registerHotkey() {
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.clipboardHistoryShortcut,
                                            fallback: .clipboardDefault)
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
                guard id.signature == 0x5655_434C, id.id == 3
                else { return OSStatus(eventNotHandledErr) }
                let service = Unmanaged<ClipboardHistoryService>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { service.toggleHistoryWindow() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
        }
        let id = EventHotKeyID(signature: 0x5655_434C, id: 3) // 'VUCL'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.carbonKeyCode,
                                         shortcut.carbonModifiers,
                                         id, GetEventDispatcherTarget(), 0, &ref)
        if status == noErr, let ref {
            hotKeyRef = ref
            registeredShortcut = shortcut
            shortcutRegistrationFailed = false
            SystemShortcutTakeover.claim(DefaultsKey.clipboardHistoryShortcut, shortcut: shortcut)
        } else {
            hotKeyRef = nil
            registeredShortcut = nil
            shortcutRegistrationFailed = true
        }
    }

    /// Lets go of the global key while a shortcut field is listening, so the
    /// user can record the very combination this feature uses. The next
    /// `syncWithPreferences` takes it back.
    func suspendShortcut() { unregisterHotkey() }

    private func unregisterHotkey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            SystemShortcutTakeover.release(DefaultsKey.clipboardHistoryShortcut)
        }
        hotKeyRef = nil
        registeredShortcut = nil
        shortcutRegistrationFailed = false
    }

    // MARK: - Quick window

    func toggleQuickPreview() {
        setQuickPreviewPresented(!quickPreviewPresented)
    }

    func setQuickPreviewPresented(_ presented: Bool) {
        guard presented != quickPreviewPresented else { return }
        quickPreviewPresented = presented
        UserDefaults.standard.set(presented, forKey: DefaultsKey.clipboardHistoryQuickPreview)
        // The List window grows to make room for its inspector.
        guard quickLayout == .list, let panel, panel.isVisible else { return }
        let previousFrame = panel.frame
        resize(panel, to: preferredPanelSize(visibleFrame: panel.screen?.visibleFrame
                                            ?? NSScreen.pointerVisibleFrame),
               around: previousFrame, animated: true)
    }

    func previewQuickSelection() {
        if quickLayout == .list {
            toggleQuickPreview()
        } else if let entry = selectedQuickEntry {
            showShelfPreview(entry)
        }
    }

    func showShelfPreview(_ entry: ClipboardHistoryEntry, loadLinkImmediately: Bool = false,
                          editText: Bool = false) {
        guard quickLayout == .cards, let shelf = panel, shelf.isVisible, !shelfIsClosing,
              !quickShelfPrivacyEnabled, let screen = shelf.screen else { return }

        closeShelfPreview()
        let language = L10n.shared.language
        let text = FeatureStrings.clipboard(language)
        let entry = entries.first(where: { $0.id == entry.id }) ?? entry
        let title = entry.customTitle ?? ClipboardShelfStrings.forLanguage(language).typeName(entry.shelfContentType)
        let link = editText ? nil : entry.shelfLink
        let card = quickCardFrames[entry.id].map { rect in
            CGRect(x: shelf.frame.minX + rect.minX, y: shelf.frame.maxY - rect.maxY,
                   width: rect.width, height: rect.height)
        }
        let frame = quickShelfEdge.previewFrame(beside: shelf.frame, within: screen.visibleFrame, alignedTo: card)
        let pointer = card.flatMap { rect -> CGFloat? in
            guard !frame.intersects(rect) else { return nil }
            return quickShelfEdge.isVertical ? frame.maxY - rect.midY : rect.midX - frame.minX
        }
        let preview = ClipboardShelfPreviewPanel(contentRect: frame,
                                                 styleMask: [.borderless, .nonactivatingPanel],
                                                 backing: .buffered, defer: false)
        preview.onClose = { [weak self] in self?.closeShelfPreview(restoreFocus: true) }
        preview.title = title
        preview.backgroundColor = .clear
        preview.isOpaque = false
        preview.hasShadow = true
        preview.isLinkPreview = link != nil
        preview.isEditingText = editText
        preview.appearance = shelf.appearance ?? NSAppearance(named: .darkAqua)
        preview.isReleasedWhenClosed = false
        preview.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        preview.level = shelf.level
        let view = ClipboardShelfPreviewView(entry: entry, text: text, title: title,
                                             loadLinkImmediately: loadLinkImmediately, editText: editText,
                                             linkSnapshot: link.flatMap { shelfThumbnails.snapshots[$0] },
                                             close: { [weak preview] in preview?.performClose(nil) }) { [weak self, weak preview] snapshot in
            guard let self, let preview, self.shelfPreviewPanel === preview, let link else { return }
            self.shelfThumbnails.finish(link, snapshot: snapshot)
        }
        let chrome = ClipboardShelfPreviewChrome(edge: quickShelfEdge, pointer: pointer, content: view)
        preview.contentViewController = NSHostingController(rootView: chrome)
        preview.setFrame(frame, display: false)
        shelfPreviewPanel = preview
        shelf.addChildWindow(preview, ordered: .above)
        preview.makeKeyAndOrderFront(nil)
    }

    func closeShelfPreview(restoreFocus: Bool = false) {
        guard let preview = shelfPreviewPanel else { return }
        shelfPreviewPanel = nil
        preview.parent?.removeChildWindow(preview)
        preview.close()
        if restoreFocus, panel?.isVisible == true { panel?.makeKey() }
    }

    private func routeHistoryToIsland(toggle: Bool = false) -> Bool {
        guard ClipboardHistoryLayout.current() == .list, NotchSupport.routesClipboardWindow() else {
            return false
        }
        return NotchService.shared.showClipboard(toggle: toggle)
    }

    func toggleHistoryWindow() {
        if shelfIsClosing {
            reopenWhenShelfCloses.toggle()
            return
        }
        if routeHistoryToIsland(toggle: true) { return }
        if panel?.isVisible == true {
            hideHistoryWindow()
        } else {
            showHistoryWindow()
        }
    }

    func showHistoryWindow(preferNotch: Bool = true) {
        if shelfIsClosing {
            reopenWhenShelfCloses = true
            return
        }
        if preferNotch, routeHistoryToIsland() { return }
        let panel = ensurePanel()
        rememberPasteTarget()
        refreshQuickLayout()

        quickSourceAppsCache = nil
        quickShelfSearchExpanded = false
        quickSourcePickerPresented = false
        quickTypePickerPresented = false
        setQuickFilter(ClipboardShelfFilter())
        closeShelfPreview()

        quickQuery = ""
        clearQuickBatchSelection()
        resetQuickSelection()
        let screen = NSScreen.withMouse
        let hasShelf = quickLayout == .cards
        let topInset = hasShelf && quickShelfEdge != .bottom ? screen?.safeAreaInsets.top ?? 0 : 0
        quickShelfTopInset = topInset
        quickShelfPresented = false
        (panel as? ClipboardEdgePanel)?.setEdgeStyle(hasShelf)
        position(panel, shelfScreenFrame: screen?.frame, topInset: topInset)
        installKeyMonitor(for: panel)
        installDismissMonitors(for: panel)
        // A copy made just before opening is read while the panel does not
        // hold the keys yet, so it keeps the app it came from.
        captureIfChanged()
        if hasShelf, let first = selectedQuickEntry { selectQuickEntry(first) }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.makeKey()
        guard hasShelf else { return }
        let presentation = quickWindowPresentationID
        DispatchQueue.main.async { [weak self, weak panel] in
            guard let self, panel?.isVisible == true, !self.shelfIsClosing,
                  self.quickWindowPresentationID == presentation else { return }
            let motion = OverlayPanelMotion.edgeSlide(
                reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            )
            withAnimation(motion) { self.quickShelfPresented = true }
        }
    }

    func hideHistoryWindow(afterClosing completion: (() -> Void)? = nil) {
        guard !shelfIsClosing else { return }
        closeShelfPreview()
        cancelSearch(on: quickSearchSurface)
        // What was copied in the panel is read now, as the panel's, so a copy
        // made right after in the app behind is credited to that app.
        if panel?.isVisible == true { captureIfChanged(historyPanelClosing: true) }
        removeDismissMonitors()
        // Ordering out keeps an open confirmation attached, and it would come
        // back with its old count the next time the window opens.
        if let panel, let sheet = panel.attachedSheet { panel.endSheet(sheet) }
        let shouldSlide = quickLayout == .cards && quickShelfPresented && panel?.isVisible == true
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if shouldSlide {
            shelfIsClosing = true
            panel?.ignoresMouseEvents = true
            withAnimation(OverlayPanelMotion.edgeSlide(reduceMotion: false)) {
                quickShelfPresented = false
            } completion: { [weak self] in
                self?.finishHistoryWindowClose(completion: completion)
            }
        } else {
            quickShelfPresented = false
            finishHistoryWindowClose(completion: completion)
        }
    }

    private func finishHistoryWindowClose(completion: (() -> Void)?) {
        removeKeyMonitor()
        panel?.orderOut(nil)
        panel?.ignoresMouseEvents = false
        shelfIsClosing = false
        clearQuickBatchSelection()
        focusedShelfLinkPreviewID = nil
        shelfThumbnails.reset()
        quickPinboardEditorIsActive = false
        quickFilterChoiceIsFocused = false
        completion?()
        if reopenWhenShelfCloses {
            reopenWhenShelfCloses = false
            showHistoryWindow()
        }
    }

    func rememberPasteTarget() {
        let presentation = UUID()
        shelfPasteSession.withLock { $0 = presentation }
        quickWindowPresentationID = presentation
        let ownBundleID = Bundle.main.bundleIdentifier
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != ownBundleID,
              app.activationPolicy == .regular,
              !app.isTerminated
        else {
            pasteTargetApp = nil
            return
        }
        pasteTargetApp = app
    }

    /// The entry is already on the clipboard, so a paste that cannot follow
    /// says so the way Paste as Plain Text does (#186) instead of doing nothing.
    /// No target means the window opened over Vorssaint itself or an app
    /// without a Dock icon, where a pick is only a copy and stays silent.
    private func pasteIntoPreviousApp(_ app: NSRunningApplication?, presentation: UUID, changeCount: Int) {
        guard let app, presentation == quickWindowPresentationID else { return }
        guard !app.isTerminated else {
            NSSound.beep()
            return
        }
        guard pasteStillLands(in: app, presentation: presentation) else { return }
        app.activate(options: [])
        guard ClipboardHistoryPasteTarget.acceptsSyntheticPaste(bundleID: app.bundleIdentifier) else { return }
        guard AXIsProcessTrusted() else {
            if promptedForAccessibility {
                NSSound.beep()
            } else {
                promptedForAccessibility = true
                Permissions.shared.requestAccessibility()
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.pasteStillLands(in: app, presentation: presentation) else { return }
            self.readPasteboardChangeCount { count in
                guard count == changeCount, self.pasteStillLands(in: app, presentation: presentation) else { return }
                Self.postPasteShortcut(to: app.processIdentifier)
            }
        }
    }

    private func pasteStillLands(in app: NSRunningApplication, presentation: UUID) -> Bool {
        guard quickWindowPresentationID == presentation, panel?.isVisible != true, !anotherWindowHasKeys,
              !app.isTerminated, app.processIdentifier > 0 else { return false }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    private var anotherWindowHasKeys: Bool {
        guard let window = NSApp.keyWindow, window !== panel else { return false }
        return window.isVisible && window.isKeyWindow
    }

    private func readPasteboardChangeCount(_ completion: @escaping (Int?) -> Void) {
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { _ in
            NSPasteboard.general.changeCount
        }, then: completion)
    }

    private func pasteIntoShelfTarget(_ app: NSRunningApplication?, presentation: UUID, changeCount: Int,
                                      stackRequest: ClipboardPasteStack.Request?) {
        guard let app, pasteStillLands(in: app, presentation: presentation),
              ClipboardHistoryPasteTarget.acceptsSyntheticPaste(bundleID: app.bundleIdentifier) else {
            finishPasteStackRequest(stackRequest)
            return
        }
        guard AXIsProcessTrusted() else {
            if promptedForAccessibility {
                NSSound.beep()
            } else {
                promptedForAccessibility = true
                Permissions.shared.requestAccessibility()
            }
            finishPasteStackRequest(stackRequest)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            self.verifyAndPostShelfPaste(to: app, expectedChangeCount: changeCount,
                                         presentation: presentation, stackRequest: stackRequest)
        }
    }

    private func verifyAndPostShelfPaste(to app: NSRunningApplication, expectedChangeCount: Int,
                                         presentation: UUID, stackRequest: ClipboardPasteStack.Request?) {
        guard pasteStillLands(in: app, presentation: presentation) else {
            finishPasteStackRequest(stackRequest)
            return
        }
        let session = shelfPasteSession
        let stack = pasteStack
        let processID = app.processIdentifier
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { isExpired -> Bool in
            guard NSPasteboard.general.changeCount == expectedChangeCount, app.isActive else { return false }
            return session.withLock { current in
                guard current == presentation, !isExpired() else { return false }
                guard let stackRequest else { return Self.postPasteShortcut(to: processID) }
                return stack.withLock {
                    $0.post(stackRequest) { Self.postPasteShortcut(to: processID) }
                }
            }
        }, then: { [weak self] _ in self?.finishPasteStackRequest(stackRequest) })
    }

    @discardableResult
    private static func postPasteShortcut(to targetPID: pid_t) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source,
                                    virtualKey: CGKeyCode(kVK_ANSI_V),
                                    keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source,
                                  virtualKey: CGKeyCode(kVK_ANSI_V),
                                  keyDown: false)
        else { return false }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.postToPid(targetPID)
        keyUp.postToPid(targetPID)
        return true
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = ClipboardEdgePanel(contentRect: .zero,
                                       styleMask: ClipboardEdgePanel.listStyle,
                                       backing: .buffered, defer: false)
        panel.title = FeatureStrings.clipboard(L10n.shared.language).title
        panel.isReleasedWhenClosed = false
        // Movable-by-background turns ⌘-click into a window-background grab
        // before any row sees it, which silently broke modifier clicks on
        // rows. The title bar strip still drags the window.
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let sizeLimit = ClipboardPanelSizeLimit(minimumContentSize: { [weak self] in self?.panelMinimumContentSize() },
                                               visibleFrame: { $0.screen?.visibleFrame ?? NSScreen.pointerVisibleFrame })
        panel.delegate = sizeLimit
        panelSizeLimit = sizeLimit
        let host = NSHostingController(rootView: ClipboardQuickPanelView())
        // AppKit owns the window size; SwiftUI fills its content view.
        host.sizingOptions = []
        panel.contentViewController = host
        observePanelGeometry(panel)
        self.panel = panel
        return panel
    }

    private func observePanelGeometry(_ panel: NSPanel) {
        panelResizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification, object: panel, queue: .main
        ) { [weak self, weak panel] _ in
            guard let self, let panel, panel.isVisible, !self.adjustingPanelFrame else { return }
            self.savePanelSize(panel)
            // Resizing from the left or bottom also moves the origin, but
            // AppKit does not send didMove when the size changes with it.
            self.savePanelPosition(panel)
        }
        panelMoveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification, object: panel, queue: .main
        ) { [weak self, weak panel] _ in
            guard let self, let panel else { return }
            self.savePanelPosition(panel)
        }
    }

    /// Read on every opening, so a layout picked in Settings applies the next
    /// time the window opens.
    private func refreshQuickLayout() {
        let defaults = UserDefaults.standard
        let layout = ClipboardHistoryLayout.current(in: defaults)
        if quickLayout != layout { quickLayout = layout }
        quickShelfEdge = defaults.string(forKey: DefaultsKey.clipboardShelfEdge)
            .flatMap(ClipboardShelfEdge.init(rawValue:)) ?? .bottom
        quickShelfClick = defaults.string(forKey: DefaultsKey.clipboardShelfClick)
            .flatMap(ClipboardShelfClick.init(rawValue:)) ?? .select
    }

    /// The list keeps room for the batch actions and the preview while the
    /// user resizes it. The shelf does not resize.
    private func panelMinimumContentSize() -> NSSize? {
        quickLayout == .list ? ClipboardHistoryWindowSizing.minimumSize(preview: quickPreviewPresented) : nil
    }

    private func preferredPanelSize(visibleFrame: NSRect) -> NSSize {
        let defaults = UserDefaults.standard
        return ClipboardHistoryWindowSizing.contentSize(
            preview: quickPreviewPresented,
            savedWidth: defaults.double(forKey: DefaultsKey.clipboardHistoryWindowWidth),
            savedHeight: defaults.double(forKey: DefaultsKey.clipboardHistoryWindowHeight),
            visibleFrame: visibleFrame)
    }

    private func savePanelSize(_ panel: NSPanel) {
        guard quickLayout == .list,
              let size = ClipboardHistoryWindowSizing.savedCompactSize(
                  from: panel.contentRect(forFrameRect: panel.frame).size,
                  preview: quickPreviewPresented)
        else { return }
        UserDefaults.standard.set(Double(size.width), forKey: DefaultsKey.clipboardHistoryWindowWidth)
        UserDefaults.standard.set(Double(size.height), forKey: DefaultsKey.clipboardHistoryWindowHeight)
    }

    private func savePanelPosition(_ panel: NSPanel) {
        guard panel.isVisible, quickLayout == .list, !adjustingPanelFrame else { return }
        UserDefaults.standard.set(Double(panel.frame.minX), forKey: DefaultsKey.clipboardHistoryWindowX)
        UserDefaults.standard.set(Double(panel.frame.minY), forKey: DefaultsKey.clipboardHistoryWindowY)
    }

    /// Placed again on every open, so a changed display never strands it.
    /// Cards use the chosen edge of the screen under the pointer.
    /// The list keeps its chosen location when that display is still usable.
    private func position(_ panel: NSPanel, shelfScreenFrame: CGRect? = nil, topInset: CGFloat = 0) {
        adjustingPanelFrame = true
        defer { adjustingPanelFrame = false }
        let screen = NSScreen.pointerVisibleFrame
        switch quickLayout {
        case .cards:
            panel.styleMask.remove(.resizable)
            panel.isMovable = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .statusBar
            let frame = quickShelfEdge.frame(in: shelfScreenFrame ?? screen, topInset: topInset)
            panel.setFrame(frame, display: true, animate: false)
        case .list:
            panel.styleMask.insert(.resizable)
            panel.level = .floating
            panel.isMovable = true
            panel.isOpaque = true
            panel.backgroundColor = .windowBackgroundColor
            let defaults = UserDefaults.standard
            if defaults.object(forKey: DefaultsKey.clipboardHistoryWindowX) != nil,
               defaults.object(forKey: DefaultsKey.clipboardHistoryWindowY) != nil,
               let restored = ClipboardHistoryWindowPlacement.restoredFrame(
                   origin: NSPoint(x: defaults.double(forKey: DefaultsKey.clipboardHistoryWindowX),
                                   y: defaults.double(forKey: DefaultsKey.clipboardHistoryWindowY)),
                   visibleFrames: NSScreen.screens.map(\.visibleFrame),
                   size: preferredPanelSize(visibleFrame:)) {
                panel.setFrame(restored, display: true, animate: false)
                return
            }
            let size = preferredPanelSize(visibleFrame: screen)
            let x = screen.midX - size.width / 2
            let y = min(screen.maxY - size.height - 54, screen.midY - size.height / 2)
            panel.setFrame(NSRect(x: max(screen.minX + 16, min(x, screen.maxX - size.width - 16)),
                                  y: max(screen.minY + 16, y),
                                  width: size.width,
                                  height: size.height),
                           display: true,
                           animate: false)
        }
    }

    private func resize(_ panel: NSPanel, to contentSize: NSSize,
                        around current: NSRect, animated: Bool) {
        adjustingPanelFrame = true
        defer { adjustingPanelFrame = false }
        var target = NSRect(origin: .zero, size: contentSize)
        target.origin.x = current.midX - target.width / 2
        target.origin.y = current.midY - target.height / 2

        let visibleFrame = panel.screen?.visibleFrame ?? NSScreen.pointerVisibleFrame
        target.origin.x = max(visibleFrame.minX + 16,
                              min(target.origin.x, visibleFrame.maxX - target.width - 16))
        target.origin.y = max(visibleFrame.minY + 16,
                              min(target.origin.y, visibleFrame.maxY - target.height - 16))
        panel.setFrame(target,
                       display: true,
                       animate: animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func installKeyMonitor(for panel: NSPanel) {
        removeKeyMonitor()
        modifierMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self, weak panel] event in
            guard let self, let panel, event.window === panel else { return event }
            let held = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command]
            if held != self.quickCommandHeld { self.quickCommandHeld = held }
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            // An open confirmation owns Return and Escape.
            guard let self, let panel else { return event }
            if let preview = self.shelfPreviewPanel, event.window === preview {
                return self.handleShelfPreviewKey(event, in: preview)
            }
            guard event.window === panel, panel.attachedSheet == nil else { return event }
            if self.shelfIsClosing { return nil }
            // A multiline editor owns its normal editing keys, and any field
            // still composing owns them too. Outside composition the search
            // box keeps the list's shortcuts, as does the read-only preview:
            // only ⌘C and ⌘A, which the list declines below when nothing is
            // batch-selected, reach it.
            if self.quickShelfPrivacyEnabled {
                if event.keyCode == UInt16(kVK_Escape) { self.hideHistoryWindow() }
                return nil
            }
            if self.quickPinboardEditorIsActive { return event }
            let textEditor = panel.firstResponder as? NSTextView
            if let textView = textEditor, ClipboardHistoryFocus.textViewOwnsKeys(isComposing: textView.hasMarkedText(),
                                                      isFieldEditor: textView.isFieldEditor,
                                                      isEditable: textView.isEditable) {
                return event
            }
            let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])

            let editingQuery = textEditor?.isFieldEditor == true && !self.quickQuery.isEmpty
            if self.quickLayout == .cards, modifiers == [.command], !editingQuery,
               let collection = self.quickFilter.collection.adjacent(for: event.keyCode, boards: self.pinboards) {
                self.browseQuickCollection(collection)
                return nil
            }

            let plainTab = event.keyCode == UInt16(kVK_Tab) && modifiers.isEmpty
            if plainTab, textEditor?.isFieldEditor == true {
                guard let suggestion = self.quickSourceSuggestions.first else { return event }
                self.setQuickSourceApp(suggestion.id, completingQuery: true)
                return nil
            }

            if event.keyCode == UInt16(kVK_Escape) {
                if self.dismissQuickShelfSearch() { return nil }
                switch ClipboardHistoryEscape.action(batchCount: self.quickBatchCount) {
                case .clearBatchSelection: self.clearQuickBatchSelection()
                case .hideWindow: self.hideHistoryWindow()
                }
                return nil
            }
            let isActivationKey = [kVK_Space, kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode))
            let controlOwnsActivation = self.focusedShelfLinkPreviewID != nil || self.quickFilterChoiceIsFocused
            if controlOwnsActivation, modifiers.isEmpty, isActivationKey { return event }
            // Space previews an explicitly highlighted result. Before a card
            // is selected, spaces still go into the search field.
            if event.keyCode == UInt16(kVK_Space),
               ClipboardHistoryPreview.handlesSpace(selectionIsVisible: self.quickSelectionIsVisible,
                                                     hasModifiers: !modifiers.isEmpty) {
                if !event.isARepeat { self.previewQuickSelection() }
                return nil
            }
            if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                if self.quickLayout == .cards, self.pasteStackCount > 0, modifiers == [.command, .shift] {
                    if !event.isARepeat { self.pasteNextFromStack() }
                    return nil
                }
                if modifiers == [.command] {
                    self.toggleSelectedQuickEntryBatchSelection()
                    return nil
                }
                if modifiers == [.shift] {
                    self.copySelectedQuickEntryOnly()
                    return nil
                }
                if modifiers.isEmpty {
                    self.copySelectedQuickEntry()
                    return nil
                }
                return event
            }
            // Matched by typed character, not physical key code, so AZERTY,
            // Dvorak and friends keep their real ⌘C/⌘A (and nothing else is
            // mistaken for them). The list only claims them over the search
            // field per the support predicates.
            let key = event.charactersIgnoringModifiers?.lowercased()
            if modifiers == [.command], key == "c",
               ClipboardHistoryBatch.listOwnsCopyShortcut(batchCount: self.quickBatchCount) {
                self.copySelectedQuickEntryOnly()
                return nil
            }
            if modifiers == [.command], key == "a", self.quickLayout == .list,
               ClipboardHistoryBatch.listOwnsSelectAllShortcut(
                   batchCount: self.quickBatchCount,
                   queryIsEmpty: self.quickQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                self.selectAllQuickEntries()
                return nil
            }
            if modifiers == [.option], event.keyCode == UInt16(kVK_ANSI_P) {
                self.togglePinSelectedQuickEntry()
                return nil
            }
            if (modifiers == [.option]
                || (modifiers == [.command] && ClipboardHistoryBatch.listOwnsDeleteShortcut(batchCount: self.quickBatchCount))),
               event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
                self.removeSelectedQuickEntries()
                return nil
            }
            if let step = ClipboardHistoryNavigation.step(keyCode: event.keyCode, modifiers: modifiers,
                                                          key: key, layout: self.quickShelfIsVertical ? .list : self.quickLayout) {
                self.moveQuickSelection(step)
                return nil
            }
            if modifiers == [.command],
               let index = Self.digitIndex(for: event.keyCode) {
                self.copyQuickEntry(at: index)
                return nil
            }
            // Expand before the field editor processes the first character, including marked text.
            if self.quickLayout == .cards, !self.quickShelfSearchExpanded,
               textEditor?.isFieldEditor == true, event.specialKey == nil,
               modifiers.isDisjoint(with: [.command, .control]) {
                self.beginQuickShelfSearch()
            }
            return event
        }
    }

    private func handleShelfPreviewKey(_ event: NSEvent, in preview: ClipboardShelfPreviewPanel) -> NSEvent? {
        let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if preview.isEditingText, let editor = preview.firstResponder as? NSTextView,
           editor.hasMarkedText() { return event }
        // In the link preview, Space activates a button or scrolls the page.
        let dismisses = event.keyCode == UInt16(kVK_Escape)
            || (event.keyCode == UInt16(kVK_Space) && !preview.isLinkPreview && !preview.isEditingText)
        guard modifiers.isEmpty, dismisses else { return event }
        if !event.isARepeat { closeShelfPreview(restoreFocus: true) }
        return nil
    }

    private func installDismissMonitors(for panel: NSPanel) {
        removeDismissMonitors()
        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible, panel.attachedSheet == nil else { return event }
            if let preview = self.shelfPreviewPanel, Self.window(event.window, belongsTo: preview) { return event }
            if !Self.window(event.window, belongsTo: panel), !Self.mouseIsInside(panel) {
                self.hideHistoryWindow()
            } else {
                self.closeShelfPreview()
            }
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible, panel.attachedSheet == nil else { return }
            if event.windowNumber != panel.windowNumber, !Self.mouseIsInside(panel),
               // Every key on the Accessibility Keyboard is a click outside this
               // panel. Dismissing on those makes the panel impossible to type into.
               !AssistiveKeyboard.ownsCocoaPoint(NSEvent.mouseLocation) {
                self.hideHistoryWindow()
            }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier,
                  app.bundleIdentifier != AssistiveKeyboard.bundleID
            else { return }
            self.hideHistoryWindow()
        }
    }

    private static func mouseIsInside(_ panel: NSPanel) -> Bool {
        panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }

    /// The panel or a window it owns, such as a card's preview popover: a
    /// click there is not a click away from the history.
    private static func window(_ window: NSWindow?, belongsTo panel: NSPanel) -> Bool {
        var current = window
        while let candidate = current {
            if candidate === panel { return true }
            current = candidate.parent
        }
        return false
    }

    private func removeDismissMonitors() {
        if let localClickMonitor {
            NSEvent.removeMonitor(localClickMonitor)
            self.localClickMonitor = nil
        }
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let modifierMonitor {
            NSEvent.removeMonitor(modifierMonitor)
            self.modifierMonitor = nil
        }
        quickCommandHeld = false
    }

    private func resetQuickSelection() {
        quickSelectionID = nil
        // The shelf shows its first card chosen until a search starts: Space
        // then types instead of previewing.
        quickSelectionIsVisible = quickLayout == .cards && quickQuery.isEmpty
    }

    func activateQuickCard(_ entry: ClipboardHistoryEntry, selectingOnly: Bool) {
        // A second click during dismissal must not replace the pending paste.
        guard !shelfIsClosing, !quickShelfPrivacyEnabled else { return }
        if selectingOnly {
            selectQuickEntry(entry)
        } else {
            copyQuickEntry(entry)
        }
    }

    func previewQuickEntry(_ entry: ClipboardHistoryEntry) {
        selectQuickEntry(entry)
        setQuickPreviewPresented(true)
    }

    func openClipboardSettings() {
        hideHistoryWindow()
        SettingsRouter.shared.page = .clipboard
        (NSApp.delegate as? AppDelegate)?.openSettingsWindow()
    }

    private var quickBatchEntries: [ClipboardHistoryEntry] {
        guard !quickBatchEntryIDs.isEmpty else { return [] }
        if quickSearchIsActive {
            return filteredQuickEntries.filter { quickBatchEntryIDs.contains($0.id) }
        }
        let allIDs = entries.map(\.id)
        let indexes = ClipboardHistoryBatch.orderedSelectedIndexes(allIDs: allIDs,
                                                                  selectedIDs: quickBatchEntryIDs)
        return indexes.map { entries[$0] }
    }

    private func quickEntriesForPrimaryAction() -> [ClipboardHistoryEntry] {
        let batch = quickBatchEntries
        if !batch.isEmpty { return batch }
        guard let entry = selectedQuickEntry else { return [] }
        return [entry]
    }

    private func pruneQuickBatchSelection() {
        let validIDs = Set(entries.map(\.id))
        quickBatchEntryIDs = Set(quickBatchEntryIDs.filter { validIDs.contains($0) })
    }

    private static func digitIndex(for keyCode: UInt16) -> Int? {
        switch Int(keyCode) {
        case kVK_ANSI_1, kVK_ANSI_Keypad1: return 0
        case kVK_ANSI_2, kVK_ANSI_Keypad2: return 1
        case kVK_ANSI_3, kVK_ANSI_Keypad3: return 2
        case kVK_ANSI_4, kVK_ANSI_Keypad4: return 3
        case kVK_ANSI_5, kVK_ANSI_Keypad5: return 4
        case kVK_ANSI_6, kVK_ANSI_Keypad6: return 5
        case kVK_ANSI_7, kVK_ANSI_Keypad7: return 6
        case kVK_ANSI_8, kVK_ANSI_Keypad8: return 7
        case kVK_ANSI_9, kVK_ANSI_Keypad9: return 8
        default: return nil
        }
    }

    /// A highlighted entry that left the results falls back to the first.
    private func selectedQuickIndex(in matches: [ClipboardHistoryEntry]) -> Int {
        matches.firstIndex { $0.id == quickSelectionID } ?? 0
    }
}

private final class ClipboardShelfPreviewPanel: OverlayPanel {
    override var canBecomeKey: Bool { true }

    var isLinkPreview = false
    var isEditingText = false
    var onClose: (() -> Void)?

    override func performClose(_ sender: Any?) {
        if let onClose { onClose() } else { super.performClose(sender) }
    }
}

private final class ClipboardEdgePanel: OverlayPanel {
    static let listStyle: NSWindow.StyleMask = [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel]
    private static let edgeStyle: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]

    override var canBecomeKey: Bool { true }

    func setEdgeStyle(_ usesEdge: Bool) {
        let style = usesEdge ? Self.edgeStyle : Self.listStyle
        if styleMask != style { styleMask = style }
        hasShadow = !usesEdge
        guard !usesEdge else { return }
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // A titled AppKit panel rounds all four corners and fits to the
        // visible frame. The borderless shelf draws only its inward corners.
        if styleMask == Self.edgeStyle { return frameRect }
        return super.constrainFrameRect(frameRect, to: screen)
    }
}

/// File-backed storage for copied images: PNGs live in Application Support
/// (UserDefaults would balloon with base64), named by UUID and swept against
/// the live entry list after every save.
enum ClipboardImageStore {
    /// Decoded thumbnails retained between panel uses. Visible rows retain
    /// their own images; an evicted preview is decoded again from disk when
    /// needed. The cache itself enforces the budget: 32 MiB and at most 120
    /// entries, least recently used first, and gives half of it back on memory
    /// pressure.
    private static let thumbnails: ThumbnailCache<String, NSImage> = {
        let cache = ThumbnailCache<String, NSImage>(byteBudget: 32 * 1024 * 1024,
                                                    countLimit: 120)
        cache.monitorMemoryPressure()
        return cache
    }()

    static var directory: URL? {
        PrivateFileStore.containerURL?
            .appendingPathComponent("ClipboardImages", isDirectory: true)
    }

    static func store(_ data: Data) -> String? {
        guard let directory else { return nil }
        PrivateFileStore.createDirectory(at: directory)
        let name = UUID().uuidString + ".png"
        guard PrivateFileStore.write(data, to: directory.appendingPathComponent(name)) else {
            return nil
        }
        return name
    }

    static func imageData(named name: String) -> Data? {
        guard let directory else { return nil }
        return try? Data(contentsOf: directory.appendingPathComponent(name))
    }

    /// Downsampled preview for list rows, cached; loading full PNGs per row
    /// would drag the quick window. The decode itself lives in `Downsampler`.
    static func thumbnail(named name: String) -> NSImage? {
        thumbnail(for: .stored(name: name))
    }

    /// Where a list thumbnail comes from; also its identity for a row that
    /// loads it asynchronously.
    enum ThumbnailSource: Hashable {
        case stored(name: String)
        case file(path: String, maxPixelSize: CGFloat = 480)
    }

    static func cachedThumbnail(_ source: ThumbnailSource) -> NSImage? {
        thumbnails.value(for: key(for: source))
    }

    /// The same downsample as the synchronous lookups, off the main thread.
    /// A screenshot PNG takes tens of milliseconds to decode, and once the
    /// history held more screenshots than the cache fits, rows that decoded
    /// while drawing redid it on every search keystroke and froze the field.
    /// A row that is filtered out or scrolled away before its turn cancels
    /// its decode instead of queueing work nobody will see. The cache owns the
    /// decode lane and does nothing on the caller's thread on a miss.
    static func loadThumbnail(_ source: ThumbnailSource) async -> NSImage? {
        await thumbnails.value(for: key(for: source)) {
            guard let decoded = decodeThumbnail(source) else { return nil }
            return (value: decoded.image, cost: decoded.cost)
        }
    }

    private static func key(for source: ThumbnailSource) -> String {
        switch source {
        case .stored(let name):
            return "stored:\(name)"
        case .file(let path, let maxPixelSize):
            return "file:\(path):\(Int(maxPixelSize))"
        }
    }

    /// One decode for both thumbnail sources, on the caller's thread.
    private static func decodeThumbnail(_ source: ThumbnailSource) -> Downsampler.Thumbnail? {
        switch source {
        case .stored(let name):
            guard let directory else { return nil }
            return Downsampler.thumbnail(at: directory.appendingPathComponent(name), maxPixelSize: 480)
        case .file(let path, let maxPixelSize):
            guard isImageFile(atPath: path) else { return nil }
            return Downsampler.thumbnail(at: URL(fileURLWithPath: path), maxPixelSize: maxPixelSize)
        }
    }

    /// The Finder icon for a path, cached: the workspace lookup is a round
    /// trip, and a list row asks for it every time it is drawn.
    static func fileIcon(atPath path: String) -> NSImage {
        if let cached = fileIcons.object(forKey: path as NSString) { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        fileIcons.setObject(icon, forKey: path as NSString)
        fileIconPaths = fileIconPaths.filter { fileIcons.object(forKey: $0 as NSString) != nil }
        fileIconPaths.insert(path)
        return icon
    }

    private static var fileIconPaths: Set<String> = []
    private static let fileIcons: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()

    static func isImageFile(atPath path: String) -> Bool {
        ClipboardHistoryImageSupport.isImageFilePath(path)
    }

    /// Downsampled preview for a copied image file on disk, cached.
    static func fileThumbnail(atPath path: String, maxPixelSize: CGFloat = 480) -> NSImage? {
        thumbnail(for: .file(path: path, maxPixelSize: maxPixelSize))
    }

    /// A cache hit returns the retained image; a miss decodes once on the
    /// caller's thread and stores it with the bitmap cost it really occupies.
    private static func thumbnail(for source: ThumbnailSource) -> NSImage? {
        let key = key(for: source)
        if let cached = thumbnails.value(for: key) { return cached }
        guard let decoded = decodeThumbnail(source) else { return nil }
        thumbnails.insert(decoded.image, cost: decoded.cost, for: key)
        return decoded.image
    }

    static func imageDimensions(atPath path: String) -> (width: Int, height: Int)? {
        guard isImageFile(atPath: path) else { return nil }
        let url = URL(fileURLWithPath: path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        guard let rawWidth = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let rawHeight = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              rawWidth > 0, rawHeight > 0
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value ?? 1
        if (5...8).contains(orientation) {
            return (rawHeight, rawWidth)
        }
        return (rawWidth, rawHeight)
    }

    static func imageDimensionsLabel(atPath path: String) -> String? {
        guard let dim = imageDimensions(atPath: path) else { return nil }
        return "\(dim.width)×\(dim.height)"
    }

    static func fileSizeString(atPath path: String) -> String? {
        guard let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.fileSizeKey]),
              let bytes = values.fileSize, bytes >= 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    static func cleanup(keeping names: Set<String>, filePaths: Set<String>) {
        for path in fileIconPaths where !filePaths.contains(path) {
            fileIcons.removeObject(forKey: path as NSString)
        }
        fileIconPaths.formIntersection(filePaths)
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory,
                                                                       includingPropertiesForKeys: nil)
        else { return }
        for file in files where !names.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
            thumbnails.removeValue(for: key(for: .stored(name: file.lastPathComponent)))
        }
    }
}

/// The hosting view rewrites the window's size limits on its first layout
/// pass, so a contentMinSize set on the panel is lost. Enforce the minimum
/// while the user resizes instead. The shelf has no minimum: it does not
/// resize and takes the size of the screen.
private final class ClipboardPanelSizeLimit: NSObject, NSWindowDelegate {
    private let minimumContentSize: () -> NSSize?
    private let visibleFrame: (NSWindow) -> NSRect

    init(minimumContentSize: @escaping () -> NSSize?, visibleFrame: @escaping (NSWindow) -> NSRect) {
        self.minimumContentSize = minimumContentSize
        self.visibleFrame = visibleFrame
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let contentSize = minimumContentSize() else { return frameSize }
        let minimum = sender.frameRect(forContentRect: NSRect(origin: .zero, size: contentSize)).size
        return ClipboardHistoryWindowSizing.constrainedSize(
            NSSize(width: max(minimum.width, frameSize.width),
                   height: max(minimum.height, frameSize.height)),
            visibleFrame: visibleFrame(sender))
    }
}
