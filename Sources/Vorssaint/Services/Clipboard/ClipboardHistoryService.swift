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
    @Published private(set) var isRunning = false {
        didSet {
            // A stop and restart can both finish before the next target check.
            if oldValue != isRunning { pendingCommandBarPaste?.cancel() }
        }
    }
    @Published private(set) var shortcutRegistrationFailed = false
    @Published private(set) var quickBatchEntryIDs: Set<UUID> = []
    @Published var quickQuery = "" {
        didSet {
            if quickQuery != oldValue {
                resetQuickSelection()
                setQuickActionsPresented(false)
            }
        }
    }
    /// The highlighted entry itself, not its row: a copy arriving while the
    /// window is open inserts above it, and a position would then point at
    /// a different entry than the one Return is about to paste.
    @Published private(set) var quickSelectionID: UUID?
    @Published private(set) var quickSelectionIsVisible = false
    @Published private(set) var quickWindowPresentationID = UUID()
    @Published private(set) var quickPreviewPresented = UserDefaults.standard.bool(
        forKey: DefaultsKey.clipboardHistoryQuickPreview
    )
    /// The ⌘K action card for the selected entry, modeled on the Command bar's
    /// action list.
    @Published private(set) var quickActionsPresented = false
    @Published private(set) var quickActionIndex = 0
    /// Set when the action card asks the preview sidebar to enter edit mode.
    @Published private(set) var quickEditRequest: UUID?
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
    private var copyInFlight = false
    private static let pasteboardTimeout: TimeInterval = 5
    private var panel: NSPanel?
    var historyWindow: NSWindow? { panel }
    private var panelResizeObserver: NSObjectProtocol?
    private var panelMoveObserver: NSObjectProtocol?
    private var adjustingPanelFrame = false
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
    private var pasteTargetNeedsActivation = false
    private var plainPasteTargetPID: pid_t?
    private weak var pendingPlainPaste: ClipboardHistoryPasteRequest?
    private weak var pendingCommandBarPaste: ClipboardHistoryPasteRequest?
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
        copyRecordingChangeCount(selectedEntries) { completion($0 != nil) }
    }

    private func copyRecordingChangeCount(_ selectedEntries: [ClipboardHistoryEntry],
                                          completion: @escaping (Int?) -> Void) {
        guard !selectedEntries.isEmpty else {
            completion(nil)
            return
        }
        writeToPasteboard(selectedEntries) { [weak self] changeCount in
            if changeCount != nil {
                self?.touch(selectedEntries.map(\.id))
                self?.latestPasteboardEntry = selectedEntries.count == 1 ? selectedEntries[0] : nil
            }
            completion(changeCount)
        }
    }

    /// Freeze the last count seen before the pick. When capture is off, the
    /// bar takes its own count while showing previously saved rows.
    var observedChangeCount: Int? {
        isRunning && !captureState.needsBaseline ? lastChangeCount : nil
    }

    /// A copy made just before the bar opened would otherwise wait for the
    /// next poll, and a pick made before it would look out of date.
    func readCopiesForCommandBar() { captureIfChanged() }

    /// Edits keep the ID. Only changes to metadata, including promotion
    /// after a successful copy, may leave a displayed row valid.
    func containsCommandBarEntry(_ entry: ClipboardHistoryEntry) -> Bool {
        guard let current = entries.first(where: { $0.id == entry.id }) else { return false }
        return current.kind == entry.kind && current.text.utf8.elementsEqual(entry.text.utf8)
            && current.imageFile == entry.imageFile && current.filePaths == entry.filePaths
    }

    func copyForCommandBar(_ entry: ClipboardHistoryEntry, expected: Int,
                           request: ClipboardHistoryPasteRequest, isCurrent: @escaping () -> Bool,
                           completion: @escaping (Int?) -> Void) {
        pendingCommandBarPaste = request
        writeToPasteboard([entry], paste: (expected, request, isCurrent)) { [weak self] count in
            guard let count else { completion(nil); return }
            guard isCurrent() else {
                if self?.lastChangeCount == count { self?.latestPasteboardEntry = nil }
                completion(nil)
                return
            }
            self?.touch([entry.id])
            self?.latestPasteboardEntry = entry
            completion(count)
        }
    }

    /// Failure includes an expired request. The lane remains serialized and
    /// admission stays occupied until the underlying operation actually ends.
    private func writeToPasteboard(_ list: [ClipboardHistoryEntry],
                                   paste: (expected: Int, request: ClipboardHistoryPasteRequest,
                                           isCurrent: () -> Bool)? = nil,
                                   completion: @escaping (Int?) -> Void) {
        guard !copyInFlight, let write = Self.plannedWrite(for: list) else {
            completion(nil)
            return
        }
        copyInFlight = true
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { isExpired -> ClipboardHistoryWriteResult? in
            if let paste {
                return write.writeForPaste(to: NSPasteboard.general, expected: paste.expected,
                                           isCurrent: { TransientPaste.confirmOnMain(paste.isCurrent) },
                                           isCancelled: { isExpired() || !paste.request.isValid })
            }
            return write.write(to: NSPasteboard.general, isExpired: isExpired)
        }, then: { result in
            completion(result?.succeeded == true ? result?.changeCount : nil)
        }, didFinish: { [weak self] result in
            guard let self else { return }
            self.copyInFlight = false
            // Consume our mutation even if result delivery already expired.
            // This also excludes a partial write whose required format failed.
            if let result {
                self.lastChangeCount = max(self.lastChangeCount, result.changeCount)
                // The poll will skip this count. A failed or expired claim
                // must not leave the previous copy in the menu bar.
                if let paste, self.lastChangeCount == result.changeCount,
                   !result.succeeded || !paste.request.isValid {
                    self.latestPasteboardEntry = nil
                }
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
        let previousEntries = entries
        // entries.remove(at:) below drops the entry for a moment before it is
        // reinserted, and entries' own didSet reconciles latestPasteboardEntry
        // against whatever is there right then — so if this is the entry it
        // points to, that intermediate absence nils it out and nothing here
        // sets it back, since a pin change is not a new promoted copy.
        // Restored by looking it up again once the move actually lands.
        let previousPasteboardEntry = latestPasteboardEntry
        var updated = entries.remove(at: index)
        let pinning = !updated.isPinned
        if updated.isPinned {
            updated = ClipboardHistoryEditing.unpinned(updated)
            entries.insert(updated, at: firstRecentIndex)
        } else {
            updated.pinnedAt = Date()
            entries.insert(updated, at: 0)
        }
        normalizeEntryOrder()
        trimToLimit()
        let reverted: Bool
        if entries.contains(where: { $0.id == entry.id }),
           ClipboardHistoryEditing.preservesPinnedEntries(from: previousEntries, in: entries),
           !pinning || ClipboardHistoryEditing.pinnedEntriesFit(entries, byteLimit: encodedHistoryByteLimit) {
            reverted = false
        } else {
            entries = previousEntries
            reverted = true
        }
        if let current = previousPasteboardEntry, current.id == entry.id {
            latestPasteboardEntry = entries.first {
                $0.id == current.id && $0.text == current.text
            }
        }
        guard !reverted else { return }
        save()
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
        let previousEntries = entries
        entries[index].text = text
        return keepEdit(of: entry.id, from: previousEntries)
    }

    @discardableResult
    func setNote(_ entry: ClipboardHistoryEntry, to draft: String) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return false }
        let note = ClipboardHistoryEditing.normalizedNote(draft)
        if entries[index].note == note { return true }
        let previousEntries = entries
        entries[index].note = note
        return keepEdit(of: entry.id, from: previousEntries, mustStaySaved: true)
    }

    /// Asks for the entry's note above whatever is showing it; beeps when the note can't be kept.
    func promptNote(for entry: ClipboardHistoryEntry, in window: @escaping () -> NSWindow?) {
        let text = FeatureStrings.clipboard(L10n.shared.language)
        // Let the context menu close before the dialog opens.
        DispatchQueue.main.async { [weak self] in
            guard let value = NSAlert.textAboveIsland(text.noteTitle, initial: entry.note ?? "",
                                                      placeholder: text.noteTitle,
                                                      action: text.save, cancel: text.cancel,
                                                      over: window())
            else { return }
            if self?.setNote(entry, to: value) == false { NSSound.beep() }
        }
    }

    /// Keeps an in-place edit of one entry and saves it, or puts `previousEntries`
    /// back when trimming would drop the entry or any pinned entry. A note also
    /// needs an unpinned entry to still fit the saved file.
    private func keepEdit(of id: UUID, from previousEntries: [ClipboardHistoryEntry],
                          mustStaySaved: Bool = false) -> Bool {
        trimToLimit()
        guard let edited = entries.first(where: { $0.id == id }),
              ClipboardHistoryEditing.preservesPinnedEntries(from: previousEntries, in: entries),
              edited.isPinned
                ? ClipboardHistoryEditing.pinnedEntriesFit(entries, byteLimit: encodedHistoryByteLimit)
                : !mustStaySaved
                    || ClipboardHistoryEditing.recentEntryFits(id, in: entries, byteLimit: encodedHistoryByteLimit)
        else {
            entries = previousEntries
            return false
        }
        save()
        return true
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

    var filteredQuickEntries: [ClipboardHistoryEntry] {
        filteredEntries(matching: quickQuery)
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
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedQuery.isEmpty {
            filterCache[surface] = (query, entriesStamp, imageLabel, entries)
            return entries
        }
        let candidates = searchCache.candidates(for: entries,
                                                stamp: entriesStamp,
                                                imageLabel: imageLabel)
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

    /// The window leaves the screen at once; the paste waits for the write,
    /// because pasting before it lands would paste whatever the user had
    /// copied before. A stale entry leaves the clipboard untouched and pastes
    /// nothing at all.
    func copyQuickEntry(_ entry: ClipboardHistoryEntry) {
        copyQuickEntries([entry])
    }

    func copyQuickEntries(_ selectedEntries: [ClipboardHistoryEntry])
    {
        let target = pasteTargetApp
        let needsActivation = pasteTargetNeedsActivation
        let presentation = quickWindowPresentationID
        hideHistoryWindow()
        pasteTargetApp = nil
        pasteTargetNeedsActivation = false
        copyRecordingChangeCount(selectedEntries)
        { [weak self] changeCount in
            guard let changeCount else
            {
                NSSound.beep()
                return
            }
            self?.pasteIntoPreviousApp(target, presentation: presentation,
                                       changeCount: changeCount,
                                       needsActivation: needsActivation)
        }
    }

    func editImage(_ entry: ClipboardHistoryEntry) {
        if let url = ClipboardHistoryImageSupport.copiedImageFileURL(entry) {
            guard AppFeature.screenshot.isAvailable else { return }
            hideHistoryWindow()
            (NSApp.delegate as? AppDelegate)?.closePopover()
            ScreenshotService.shared.editImage(at: url)
            return
        }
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

    /// No paste follows these two, so nothing has to wait for the write: the
    /// window closes now and a stale entry simply leaves the clipboard as the
    /// user left it.
    func copyOnlyQuickEntry(_ entry: ClipboardHistoryEntry)
    {
        // Closing first lets its last check read what the panel copied
        // before this write replaces it.
        hideHistoryWindow()
        copy(entry)
        {
            if !$0
            {
                NSSound.beep()
            }
        }
        pasteTargetApp = nil
        pasteTargetNeedsActivation = false
    }

    func copyOnlyQuickEntries(_ selectedEntries: [ClipboardHistoryEntry])
    {
        hideHistoryWindow()
        copy(selectedEntries)
        {
            if !$0
            {
                NSSound.beep()
            }
        }
        pasteTargetApp = nil
        pasteTargetNeedsActivation = false
    }

    /// Copies a file entry's paths as plain text (one per line). When capture
    /// is running, the path text is also recorded as its own text entry since
    /// the poll skips Vorssaint's own pasteboard writes.
    func copyQuickPaths(of entry: ClipboardHistoryEntry)
    {
        let text = entry.filePaths.joined(separator: "\n")
        guard !text.isEmpty else
        {
            return
        }
        hideHistoryWindow()
        pasteTargetApp = nil
        pasteTargetNeedsActivation = false
        writeToPasteboard([ClipboardHistoryEntry(text: text)])
        { [weak self] changeCount in
            guard changeCount != nil else
            {
                NSSound.beep()
                return
            }
            if self?.isRunning == true
            {
                self?.promote(text, source: nil, keepsSource: false)
            }
        }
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
        invalidatePlainPaste()
        timer?.invalidate()
        timer = nil
        retentionTimer?.invalidate()
        retentionTimer = nil
        isRunning = false
        ClipboardIgnoredApps.shared.setHistoryRunning(false)
        captureState.invalidate()
        pendingRestore = nil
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
                ? Self.readPasteboard(includeImagesFiles: includeImagesFiles)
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
    private static func readPasteboard(includeImagesFiles: Bool) -> CapturedContent? {
        let pasteboard = NSPasteboard.general
        // An app can mark what it puts on the pasteboard as a secret, which is
        // what the apps that keep passwords do when they hand one over. Said
        // that plainly by the app itself, it is taken at its word and the
        // content is never even read, whatever the other options say.
        // Content its app is about to take back, which is how a dictation
        // app types, is no copy either, and is left unread the same way.
        let types = pasteboard.types ?? []
        let names = types.map(\.rawValue)
        if ClipboardHistorySensitiveText.isConcealed(names) { return nil }
        if ClipboardHistorySensitiveText.isTransient(names) { return .transient }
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
            entries.removeAll { $0.id == existing.id }
            insertPromoted(ClipboardHistoryEntry(id: existing.id,
                                                 text: "",
                                                 copiedAt: Date(),
                                                 pinnedAt: existing.pinnedAt,
                                                 kind: .image,
                                                 imageFile: existing.imageFile,
                                                 imageHash: hash,
                                                 imageWidth: existing.imageWidth,
                                                 imageHeight: existing.imageHeight,
                                                 note: existing.note),
                           source: keepsSource ? existing.sourceBundleID : source)
        } else {
            guard let name = ClipboardImageStore.store(image.data) else { return }
            insertPromoted(ClipboardHistoryEntry(text: "",
                                                 kind: .image,
                                                 imageFile: name,
                                                 imageHash: hash,
                                                 imageWidth: image.width,
                                                 imageHeight: image.height), source: source)
        }
        normalizeEntryOrder()
        trimToLimit()
        save()
    }

    private func promoteFiles(_ paths: [String], source: String?, keepsSource: Bool) {
        let existing = entries.first(where: { $0.kind == .files && $0.filePaths == paths })
        entries.removeAll { $0.kind == .files && $0.filePaths == paths }
        if let existing {
            insertPromoted(ClipboardHistoryEntry(id: existing.id,
                                                 text: "",
                                                 copiedAt: Date(),
                                                 pinnedAt: existing.pinnedAt,
                                                 kind: .files,
                                                 filePaths: paths,
                                                 note: existing.note),
                           source: keepsSource ? existing.sourceBundleID : source)
        } else {
            insertPromoted(ClipboardHistoryEntry(text: "", kind: .files, filePaths: paths), source: source)
        }
        normalizeEntryOrder()
        trimToLimit()
        save()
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

        let existing = entries.first(where: { $0.kind == .text && $0.text == text })
        entries.removeAll { $0.kind == .text && $0.text == text }
        if let existing {
            insertPromoted(ClipboardHistoryEntry(id: existing.id,
                                                 text: text,
                                                 copiedAt: Date(),
                                                 pinnedAt: existing.pinnedAt,
                                                 note: existing.note),
                           source: keepsSource ? existing.sourceBundleID : source)
        } else {
            insertPromoted(ClipboardHistoryEntry(text: text), source: source)
        }
        normalizeEntryOrder()
        trimToLimit()
        save()
    }

    func trimToLimit() {
        let limit = Defaults.sanitizedClipboardHistoryLimit(
            UserDefaults.standard.integer(forKey: DefaultsKey.clipboardHistoryLimit)
        )
        let retentionDays = Defaults.sanitizedClipboardHistoryRetentionDays(
            UserDefaults.standard.integer(forKey: DefaultsKey.clipboardHistoryRetentionDays)
        )
        let trimmed = ClipboardHistoryEditing.retainedEntries(entries,
                                                              recentLimit: limit,
                                                              retentionDays: retentionDays,
                                                              ageExemptIDs: Set([editingEntryID].compactMap { $0 }))
        if trimmed != entries {
            entries = trimmed
            save()
        }
    }

    /// The saved file drops whatever it cannot hold, pinned items included, so
    /// a pin or an edit that would push them past it is refused instead.
    private var encodedHistoryByteLimit: Int { ClipboardHistoryEditing.maxEncodedHistoryBytes }

    private var firstRecentIndex: Int {
        entries.firstIndex { !$0.isPinned } ?? entries.endIndex
    }

    /// A copy taken again takes the app it came from this time.
    private func insertPromoted(_ entry: ClipboardHistoryEntry, source: String?) {
        var entry = entry
        entry.sourceBundleID = source
        if entry.isPinned {
            entries.insert(entry, at: 0)
        } else {
            entries.insert(entry, at: firstRecentIndex)
        }
        latestPasteboardEntry = entry
        capturedEntry.send(entry)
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
        entries = ClipboardHistoryEntry.restoringUniqueIDs(decoded)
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
        invalidatePlainPaste()
        TransientPaste.shared.finishHistoryRestoreBeforeTermination()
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
    func suspendShortcut() {
        invalidatePlainPaste()
        pendingCommandBarPaste?.cancel()
        unregisterHotkey()
    }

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

    struct QuickAction: Identifiable
    {
        let id: String
        let title: String
        let symbolName: String
        let isDestructive: Bool
        /// The key that runs the same action directly, when there is one.
        let keyHint: String?
        let run: () -> Void
    }

    var quickActionRows: [QuickAction]
    {
        guard let entry = selectedQuickEntry else
        {
            return []
        }
        let canReorder = quickQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canEditImage = ClipboardHistoryImageSupport.canEdit(entry) && AppFeature.screenshot.isAvailable
        return ClipboardQuickActions.kinds(for: entry,
                                           canEditImage: canEditImage,
                                           canMoveUp: canReorder && canMove(entry, .up),
                                           canMoveDown: canReorder && canMove(entry, .down))
            .map { action($0, for: entry) }
    }

    func toggleQuickActions()
    {
        setQuickActionsPresented(!quickActionsPresented)
    }

    func setQuickActionsPresented(_ presented: Bool)
    {
        guard presented != quickActionsPresented else
        {
            return
        }
        guard !presented || selectedQuickEntry != nil else
        {
            return
        }
        quickActionsPresented = presented
        quickActionIndex = 0
    }

    func moveQuickActionSelection(_ delta: Int)
    {
        let count = quickActionRows.count
        guard count > 0 else
        {
            setQuickActionsPresented(false)
            return
        }
        let clamped = min(max(quickActionIndex, 0), count - 1)
        quickActionIndex = ClipboardQuickActions.movedIndex(clamped, by: delta, count: count)
    }

    func runSelectedQuickAction()
    {
        let actions = quickActionRows
        guard !actions.isEmpty else
        {
            setQuickActionsPresented(false)
            return
        }
        let clamped = min(max(quickActionIndex, 0), actions.count - 1)
        runQuickAction(actions[clamped])
    }

    func runQuickAction(_ action: QuickAction)
    {
        setQuickActionsPresented(false)
        action.run()
    }

    func clearQuickEditRequest()
    {
        quickEditRequest = nil
    }

    private func action(_ kind: ClipboardQuickActionKind,
                        for entry: ClipboardHistoryEntry) -> QuickAction
    {
        let text = FeatureStrings.clipboard(L10n.shared.language)
        switch kind
        {
        case .paste:
            return QuickAction(id: kind.rawValue, title: L10n.shared.s.menuPaste,
                               symbolName: "doc.on.clipboard", isDestructive: false, keyHint: "↩")
            { [weak self] in
                self?.copyQuickEntry(entry)
            }
        case .copy:
            return QuickAction(id: kind.rawValue, title: text.copy,
                               symbolName: "doc.on.doc", isDestructive: false, keyHint: "⇧↩")
            { [weak self] in
                self?.copyOnlyQuickEntry(entry)
            }
        case .edit:
            return QuickAction(id: kind.rawValue, title: text.edit,
                               symbolName: "pencil", isDestructive: false, keyHint: nil)
            { [weak self] in
                if entry.kind == .text
                {
                    self?.setQuickPreviewPresented(true, persist: false)
                    self?.quickEditRequest = entry.id
                }
                else
                {
                    self?.editImage(entry)
                }
            }
        case .openLink:
            return QuickAction(id: kind.rawValue, title: text.openLink,
                               symbolName: "arrow.up.right.square", isDestructive: false, keyHint: nil)
            { [weak self] in
                guard let url = entry.linkURL else
                {
                    return
                }
                self?.hideHistoryWindow()
                NSWorkspace.shared.open(url)
            }
        case .lookUp:
            return QuickAction(id: kind.rawValue, title: text.lookUpInDictionary,
                               symbolName: "character.book.closed", isDestructive: false, keyHint: nil)
            { [weak self] in
                guard let url = ClipboardQuickActions.dictionaryURL(for: entry.text) else
                {
                    return
                }
                self?.hideHistoryWindow()
                NSWorkspace.shared.open(url)
            }
        case .showInFinder:
            return QuickAction(id: kind.rawValue, title: L10n.shared.s.cleanerRevealInFinder,
                               symbolName: "folder", isDestructive: false, keyHint: nil)
            { [weak self] in
                self?.hideHistoryWindow()
                NSWorkspace.shared.activateFileViewerSelecting(
                    entry.filePaths.map { URL(fileURLWithPath: $0) }
                )
            }
        case .copyPath:
            return QuickAction(id: kind.rawValue, title: text.copyPath,
                               symbolName: "text.quote", isDestructive: false, keyHint: nil)
            { [weak self] in
                self?.copyQuickPaths(of: entry)
            }
        case .pin:
            return QuickAction(id: kind.rawValue,
                               title: entry.isPinned ? text.unpin : text.pin,
                               symbolName: entry.isPinned ? "pin.slash" : "pin",
                               isDestructive: false, keyHint: "⌥P")
            { [weak self] in
                self?.togglePin(entry)
            }
        case .moveUp:
            return QuickAction(id: kind.rawValue, title: text.moveUp,
                               symbolName: "arrow.up", isDestructive: false, keyHint: nil)
            { [weak self] in
                self?.move(entry, .up)
            }
        case .moveDown:
            return QuickAction(id: kind.rawValue, title: text.moveDown,
                               symbolName: "arrow.down", isDestructive: false, keyHint: nil)
            { [weak self] in
                self?.move(entry, .down)
            }
        case .preview:
            return QuickAction(id: kind.rawValue, title: text.previewLabel,
                               symbolName: "doc.text.magnifyingglass",
                               isDestructive: false, keyHint: "␣")
            { [weak self] in
                self?.toggleQuickPreview()
            }
        case .delete:
            return QuickAction(id: kind.rawValue, title: text.delete,
                               symbolName: "trash", isDestructive: true, keyHint: "⌥⌫")
            { [weak self] in
                self?.remove(entry)
            }
        }
    }

    func toggleQuickPreview()
    {
        setQuickPreviewPresented(!quickPreviewPresented)
    }

    func setQuickPreviewPresented(_ presented: Bool, persist: Bool = true)
    {
        if persist
        {
            UserDefaults.standard.set(presented, forKey: DefaultsKey.clipboardHistoryQuickPreview)
        }
        guard presented != quickPreviewPresented else
        {
            return
        }
        quickPreviewPresented = presented
        // The list window grows to make room for the preview. The shelf keeps
        // its frame and gives the preview part of the strip.
        guard quickLayout == .list, let panel, panel.isVisible else
        {
            return
        }
        let previousFrame = panel.frame
        resize(panel, to: preferredPanelSize(visibleFrame: panel.screen?.visibleFrame
                                            ?? NSScreen.pointerVisibleFrame),
               around: previousFrame, animated: true)
    }

    func toggleHistoryWindow() {
        if NotchSupport.routesClipboardWindow(), NotchService.shared.showClipboard(toggle: true) { return }
        if panel?.isVisible == true, !shelfIsSlidingOut {
            hideHistoryWindow()
        } else {
            showHistoryWindow()
        }
    }

    func showHistoryWindow(preferNotch: Bool = true,
                           focusing entry: ClipboardHistoryEntry? = nil,
                           pasteTarget: NSRunningApplication? = nil)
    {
        if entry == nil, preferNotch, NotchSupport.routesClipboardWindow(), NotchService.shared.showClipboard()
        {
            return
        }
        let panel = ensurePanel()
        // Invalidate the old completion before replacing its frame animation.
        // A plain setFrame would let the slide move the reopened window again.
        shelfSlideGeneration += 1
        shelfIsSlidingOut = false
        shelfDepartureWork = []
        if let shelf = panel as? ClipboardShelfPanel, shelf.allowsFrameBelowScreen
        {
            NSAnimationContext.runAnimationGroup
            { context in
                context.duration = 0
                shelf.animator().setFrame(shelf.frame, display: false)
            }
            shelf.allowsFrameBelowScreen = false
        }
        rememberPasteTarget(fallbackApp: pasteTarget)
        refreshQuickLayout()
        quickQuery = ""
        clearQuickBatchSelection()
        resetQuickSelection()
        setQuickActionsPresented(false)
        clearQuickEditRequest()
        if let entry, filteredQuickEntries.contains(where: { $0.id == entry.id })
        {
            quickSelectionID = entry.id
            quickSelectionIsVisible = true
            // Opening on a specific entry shows its preview for this showing
            // only, without changing the user's persisted preview state.
            quickPreviewPresented = true
        }
        else
        {
            quickPreviewPresented = UserDefaults.standard.bool(
                forKey: DefaultsKey.clipboardHistoryQuickPreview
            )
        }
        position(panel)
        installKeyMonitor(for: panel)
        installDismissMonitors(for: panel)
        // A copy made just before opening is read while the panel does not
        // hold the keys yet, so it keeps the app it came from.
        captureIfChanged()
        panel.alphaValue = 1
        if quickLayout == .cards, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        {
            slideShelf(panel, in: true)
            return
        }
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    /// Bumped by every opening and closing, so a slide that finishes after a
    /// newer one began leaves the window to the newer one.
    private var shelfSlideGeneration = 0
    private var shelfIsSlidingOut = false
    /// What waits for the shelf to finish sliding away: until then it keeps
    /// the keyboard, so a Command-V sent to the app behind would land in the
    /// shelf instead.
    private var shelfDepartureWork: [() -> Void] = []

    private func afterShelfLeaves(_ work: @escaping () -> Void) {
        guard shelfIsSlidingOut else {
            work()
            return
        }
        shelfDepartureWork.append(work)
    }

    private func shelfDidLeave() {
        shelfIsSlidingOut = false
        let work = shelfDepartureWork
        shelfDepartureWork = []
        work.forEach { $0() }
    }

    /// The shelf rises from below the screen's bottom edge and sinks back
    /// there. The window is placed fully off screen at the far end, so the
    /// whole height travels.
    private func slideShelf(_ panel: NSPanel, in comingIn: Bool) {
        if !comingIn { shelfSlideGeneration += 1 }
        let generation = shelfSlideGeneration
        shelfIsSlidingOut = !comingIn
        let shown = panel.frame
        let hidden = shown.offsetBy(dx: 0, dy: -(shown.height + 8))
        (panel as? ClipboardShelfPanel)?.allowsFrameBelowScreen = true
        if comingIn {
            panel.setFrame(hidden, display: false)
            panel.orderFrontRegardless()
            panel.makeKey()
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = comingIn ? 0.3 : 0.2
            context.timingFunction = comingIn
                ? CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
                : CAMediaTimingFunction(name: .easeIn)
            panel.animator().setFrame(comingIn ? shown : hidden, display: true)
        }, completionHandler: { [weak self, weak panel] in
            guard let self, let panel, self.shelfSlideGeneration == generation else { return }
            if !comingIn {
                panel.orderOut(nil)
                self.shelfDidLeave()
            }
            (panel as? ClipboardShelfPanel)?.allowsFrameBelowScreen = false
        })
    }

    func hideHistoryWindow(forPlainPaste: Bool = false) {
        if !forPlainPaste { invalidatePlainPaste() }
        cancelSearch(on: .quick)
        // What was copied in the panel is read now, as the panel's, so a copy
        // made right after in the app behind is credited to that app.
        if !forPlainPaste, panel?.isVisible == true { captureIfChanged(historyPanelClosing: true) }
        removeKeyMonitor()
        removeDismissMonitors()
        // Ordering out keeps an open confirmation attached, and it would come
        // back with its old count the next time the window opens.
        if let panel, let sheet = panel.attachedSheet { panel.endSheet(sheet) }
        if let panel, panel.isVisible, quickLayout == .cards,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            if !shelfIsSlidingOut { slideShelf(panel, in: false) }
        } else {
            shelfSlideGeneration += 1
            panel?.orderOut(nil)
            shelfDidLeave()
        }
        clearQuickBatchSelection()
        setQuickActionsPresented(false)
        clearQuickEditRequest()
    }

    func rememberPasteTarget(fallbackApp: NSRunningApplication? = nil)
    {
        invalidatePlainPaste()
        quickWindowPresentationID = UUID()
        let ownBundleID = Bundle.main.bundleIdentifier
        if let app = NSWorkspace.shared.frontmostApplication,
           app.bundleIdentifier != ownBundleID,
           app.activationPolicy == .regular,
           !app.isTerminated
        {
            pasteTargetApp = app
            pasteTargetNeedsActivation = false
            plainPasteTargetPID = app.processIdentifier
            return
        }
        if let app = fallbackApp,
           app.bundleIdentifier != ownBundleID,
           app.activationPolicy == .regular,
           !app.isTerminated
        {
            pasteTargetApp = app
            pasteTargetNeedsActivation = true
            return
        }
        pasteTargetApp = nil
        pasteTargetNeedsActivation = false
    }

    private func invalidatePlainPaste() {
        plainPasteTargetPID = nil
        pendingPlainPaste?.cancel()
    }

    func canPastePlainText(_ entry: ClipboardHistoryEntry, presentation: UUID) -> Bool {
        guard entry.kind == .text, !entry.text.isEmpty, isRunning,
              presentation == quickWindowPresentationID,
              let app = pasteTargetApp, !app.isTerminated,
              let pid = plainPasteTargetPID, pid > 0, app.processIdentifier == pid
        else { return false }
        return ClipboardHistoryPasteTarget.acceptsSyntheticPaste(bundleID: app.bundleIdentifier)
    }

    /// Secure input blocks only the paste, which checks it before sending the
    /// keys. The pick still reaches the clipboard.
    var canCopyFromCommandBar: Bool {
        historySessionIsActive && panel?.isVisible != true && !anotherWindowHasKeys
    }

    private var plainPasteSessionIsActive: Bool {
        historySessionIsActive && !IsSecureEventInputEnabled()
    }

    private var historySessionIsActive: Bool {
        guard SessionActivity.shared.isActive, !ShortcutCapture.isCapturing,
              !CleaningModeManager.shared.isActive, NSApp.modalWindow == nil,
              let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session[kCGSessionOnConsoleKey as String] as? Bool == true
        else { return false }
        return !KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: session)
    }

    /// A history pick is already plain text. Unlike ordinary Paste, this
    /// action must leave the previous clipboard in place, even on failure.
    func pasteQuickEntryAsPlainText(_ entry: ClipboardHistoryEntry, presentation: UUID) {
        guard canPastePlainText(entry, presentation: presentation),
              let app = pasteTargetApp, let pid = plainPasteTargetPID,
              panel?.isVisible == true, panel?.attachedSheet == nil, !shelfIsSlidingOut,
              !captureState.needsBaseline, !copyInFlight
        else { NSSound.beep(); return }

        // Freeze the already observed count at the click. A fresh read queued
        // behind the shelf or a slow provider could adopt a newer copy.
        let count = lastChangeCount
        let filterSensitive = UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryFilterSensitiveText)
        let request = ClipboardHistoryPasteRequest()
        let isCurrent = { [weak self] in
            guard let self, request.isValid, self.isRunning, AppFeature.clipboardHistory.isAvailable,
                  UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryEnabled),
                  UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryFilterSensitiveText) == filterSensitive,
                  self.quickWindowPresentationID == presentation,
                  self.plainPasteTargetPID == pid, self.plainPasteSessionIsActive,
                  !self.anotherWindowHasKeys, !app.isTerminated, app.processIdentifier == pid,
                  NSWorkspace.shared.frontmostApplication == app,
                  self.entries.contains(entry), AXIsProcessTrusted()
            else { return false }
            return true
        }
        guard isCurrent() else { NSSound.beep(); return }
        if filterSensitive,
           ClipboardHistorySensitiveText.looksSensitive(entry.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            NSSound.beep()
            return
        }
        pendingPlainPaste = request
        pasteTargetApp = nil
        hideHistoryWindow(forPlainPaste: true)
        afterShelfLeaves { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                guard let self else { return }
                let canSend = { [weak self] in
                    isCurrent() && self?.panel?.isVisible == false
                }
                guard canSend(), self.lastChangeCount == count else { NSSound.beep(); return }
                TransientPaste.shared.pasteHistoryText(
                    entry.text, targetPID: pid, expectedChangeCount: count, request: request,
                    isCurrent: canSend, didFail: { NSSound.beep() })
            }
        }
    }

    /// The entry is already on the clipboard, so a paste that cannot follow
    /// says so the way Paste as Plain Text does (#186) instead of doing nothing.
    /// No target means the window opened over Vorssaint itself or an app
    /// without a Dock icon, where a pick is only a copy and stays silent.
    private func pasteIntoPreviousApp(_ app: NSRunningApplication?, presentation: UUID,
                                      changeCount: Int, needsActivation: Bool = false)
    {
        guard let app, presentation == quickWindowPresentationID else
        {
            return
        }
        guard !app.isTerminated else
        {
            NSSound.beep()
            return
        }
        guard !anotherWindowHasKeys,
              ClipboardHistoryPasteTarget.canActivateTarget(
                  targetPID: app.processIdentifier,
                  frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  ownPID: NSRunningApplication.current.processIdentifier,
                  needsActivation: needsActivation
              ) else
        {
            return
        }
        if needsActivation
        {
            ActivationHandoff.yield(to: app)
            if !app.activate(from: NSRunningApplication.current, options: [])
            {
                app.activate(options: [])
            }
        }
        else
        {
            app.activate(options: [])
        }
        guard ClipboardHistoryPasteTarget.acceptsSyntheticPaste(bundleID: app.bundleIdentifier) else
        {
            return
        }
        guard AXIsProcessTrusted() else
        {
            if promptedForAccessibility
            {
                NSSound.beep()
            }
            else
            {
                promptedForAccessibility = true
                Permissions.shared.requestAccessibility()
            }
            return
        }
        afterShelfLeaves
        { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12)
            {
                guard let self, self.pasteStillLands(in: app, presentation: presentation) else
                {
                    return
                }
                self.readPasteboardChangeCount
                { count in
                    guard count == changeCount, self.pasteStillLands(in: app, presentation: presentation) else
                    {
                        return
                    }
                    Self.postPasteShortcut(to: app.processIdentifier)
                }
            }
        }
    }

    /// Checked right before Command-V goes out, well after the pick: the
    /// window it came from must still be the last one shown and closed, and
    /// the app it was meant for must still own the keyboard. A reopened
    /// window or a switch to another app keeps the entry on the clipboard
    /// and sends nothing, so the keystroke never lands somewhere else.
    private func pasteStillLands(in app: NSRunningApplication, presentation: UUID) -> Bool {
        guard quickWindowPresentationID == presentation, panel?.isVisible != true, !anotherWindowHasKeys, !app.isTerminated
        else { return false }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    // A nonactivating panel can take the keyboard while the target remains
    // frontmost. Only this shelf, while it is sliding out, may still hold it.
    private var anotherWindowHasKeys: Bool {
        guard let window = NSApp.keyWindow, window !== panel else { return false }
        return window.isVisible && window.isKeyWindow
    }

    func readPasteboardChangeCount(_ completion: @escaping (Int?) -> Void) {
        GeneralPasteboardAccess.shared.async(timeout: Self.pasteboardTimeout, { _ in
            NSPasteboard.general.changeCount
        }, then: completion)
    }

    private static func postPasteShortcut(to targetPID: pid_t) {
        preparePasteShortcut(to: targetPID)?()
    }

    /// Resolve the layout and construct both events on main. The history
    /// action can then check clipboard ownership and send without a queue hop.
    static func preparePasteShortcut(to targetPID: pid_t,
                                     key paste: CGKeyCode = GlobalShortcut.pasteKeyCode) -> (() -> Void)? {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source,
                                    virtualKey: paste,
                                    keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source,
                                  virtualKey: paste,
                                  keyDown: false)
        else { return nil }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        return {
            keyDown.postToPid(targetPID)
            keyUp.postToPid(targetPID)
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = ClipboardShelfPanel(contentRect: .zero,
                                        styleMask: [.titled, .closable,
                                                    .fullSizeContentView, .nonactivatingPanel],
                                        backing: .buffered,
                                        defer: false)
        panel.title = FeatureStrings.clipboard(L10n.shared.language).title
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isReleasedWhenClosed = false
        // Movable-by-background turns ⌘-click into a window-background grab
        // before any row sees it, which silently broke modifier clicks on
        // rows. The title bar strip still drags the window.
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.level = ClipboardShelfPanel.historyLevel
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
        let layout = ClipboardHistoryLayout.current(in: UserDefaults.standard)
        if quickLayout != layout { quickLayout = layout }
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
    /// Cards make a shelf along the bottom edge of the screen the pointer is
    /// on, over the Dock. The list keeps its chosen location when that
    /// display is still usable.
    private func position(_ panel: NSPanel) {
        adjustingPanelFrame = true
        defer { adjustingPanelFrame = false }
        panel.level = ClipboardShelfPanel.historyLevel
        let screen = NSScreen.pointerVisibleFrame
        switch quickLayout {
        case .cards:
            panel.styleMask.remove(.resizable)
            // The shelf draws its own rounded glass or material; the window
            // behind it stays clear so the desktop shows through the glass.
            panel.isOpaque = false
            panel.backgroundColor = .clear
            let full = NSScreen.pointerFrame
            panel.setFrame(NSRect(x: full.minX + 8, y: full.minY + 8,
                                  width: full.width - 16,
                                  height: min(ClipboardHistoryWindowSizing.shelfHeight, screen.height - 16)),
                           display: true,
                           animate: false)
        case .list:
            panel.isOpaque = true
            panel.backgroundColor = .windowBackgroundColor
            panel.styleMask.insert(.resizable)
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
            guard let self, let panel, event.window === panel, panel.attachedSheet == nil else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
            let key = event.charactersIgnoringModifiers?.lowercased()
            // While the ⌘K action card is open it owns navigation and execution
            // so moving the list underneath cannot change the target entry.
            if self.quickActionsPresented
            {
                if event.keyCode == UInt16(kVK_Escape)
                    || event.keyCode == UInt16(kVK_LeftArrow)
                    || (modifiers == [.command] && key == "k")
                {
                    self.setQuickActionsPresented(false)
                    return nil
                }
                if event.keyCode == UInt16(kVK_DownArrow) || (modifiers == [.control] && key == "n")
                {
                    self.moveQuickActionSelection(1)
                    return nil
                }
                if event.keyCode == UInt16(kVK_UpArrow) || (modifiers == [.control] && key == "p")
                {
                    self.moveQuickActionSelection(-1)
                    return nil
                }
                if modifiers.isEmpty,
                   event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter)
                {
                    self.runSelectedQuickAction()
                    return nil
                }
                return modifiers.contains(.command) ? event : nil
            }
            // A multiline editor owns its normal editing keys, and any field
            // still composing owns them too. Outside composition the search
            // box keeps the list's shortcuts, as does the read-only preview:
            // only ⌘C and ⌘A, which the list declines below when nothing is
            // batch-selected, reach it.
            if let textView = panel.firstResponder as? NSTextView,
               ClipboardHistoryFocus.textViewOwnsKeys(isComposing: textView.hasMarkedText(),
                                                      isFieldEditor: textView.isFieldEditor,
                                                      isEditable: textView.isEditable) {
                return event
            }
            if event.keyCode == UInt16(kVK_Escape) {
                switch ClipboardHistoryEscape.action(batchCount: self.quickBatchCount) {
                case .clearBatchSelection: self.clearQuickBatchSelection()
                case .hideWindow: self.hideHistoryWindow()
                }
                return nil
            }
            // Finder-style Quick Look without stealing ordinary spaces typed
            // into search: the list claims Space only after arrow navigation.
            if event.keyCode == UInt16(kVK_Space),
               ClipboardHistoryPreview.handlesSpace(selectionIsVisible: self.quickSelectionIsVisible,
                                                     hasModifiers: !modifiers.isEmpty) {
                self.toggleQuickPreview()
                return nil
            }
            if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                // The shelf chooses one card at a time.
                if modifiers == [.command], self.quickLayout == .list {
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
            // Dvorak and friends keep their real ⌘C/⌘A/⌘K (and nothing else is
            // mistaken for them). The list only claims ⌘C/⌘A over the search
            // field per the support predicates.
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
            if modifiers == [.command], key == "k"
            {
                self.toggleQuickActions()
                return nil
            }
            if modifiers.isEmpty, event.keyCode == UInt16(kVK_RightArrow),
               ClipboardQuickActions.rightArrowOpensActions(
                   layout: self.quickLayout,
                   settingEnabled: UserDefaults.standard.bool(forKey: DefaultsKey.clipboardArrowOpensActions),
                   selectionIsVisible: self.quickSelectionIsVisible
               )
            {
                self.setQuickActionsPresented(true)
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
                                                          key: key, layout: self.quickLayout) {
                self.moveQuickSelection(step)
                return nil
            }
            if modifiers == [.command],
               let index = Self.digitIndex(for: event.keyCode) {
                self.copyQuickEntry(at: index)
                return nil
            }
            return event
        }
    }

    private func installDismissMonitors(for panel: NSPanel) {
        removeDismissMonitors()
        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible else { return event }
            // The note dialog is app-modal: clicks in it are no click outside.
            if !Self.window(event.window, belongsTo: panel), !Self.mouseIsInside(panel),
               NSApp.modalWindow == nil {
                self.hideHistoryWindow()
            }
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible else { return }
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
            if candidate === panel || candidate.sheetParent === panel { return true }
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
        guard !shelfIsSlidingOut else { return }
        if selectingOnly {
            selectQuickEntry(entry)
        } else {
            copyQuickEntry(entry)
        }
    }

    private func selectQuickEntry(_ entry: ClipboardHistoryEntry) {
        // Each publish redraws the window; a click on the chosen card changes nothing.
        if quickSelectionID != entry.id { quickSelectionID = entry.id }
        if !quickSelectionIsVisible { quickSelectionIsVisible = true }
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

/// AppKit keeps a titled window's frame on screen, which would cut the
/// shelf's slide short at the bottom edge. The constraint is lifted only
/// while the shelf slides.
private final class ClipboardShelfPanel: OverlayPanel {
    // A focused floating window can reach status bar level in full screen.
    // Stay one step above it, below pop-up menus and screen shields.
    static let historyLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)

    var allowsFrameBelowScreen = false

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        allowsFrameBelowScreen ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }
}
