// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ShelfSelectionSupport {
    /// Escape clears the Shelf selection only when pressed on its own. Keeping
    /// modifier-bearing variants available avoids swallowing future shortcuts.
    static func isClearSelectionShortcut(keyCode: UInt16,
                                         hasSelectionModifiers: Bool) -> Bool {
        keyCode == 53 && !hasSelectionModifiers
    }

    /// The visible ids covered by a shift-click, from the last tile the user
    /// touched to the clicked tile, inclusive and in either direction.
    static func rangeSelectionIDs<ID: Equatable>(allIDs: [ID],
                                                 anchorID: ID?,
                                                 targetID: ID) -> [ID] {
        guard let target = allIDs.firstIndex(of: targetID) else { return [] }
        let anchor = anchorID.flatMap { allIDs.firstIndex(of: $0) } ?? target
        let bounds = min(anchor, target)...max(anchor, target)
        return Array(allIDs[bounds])
    }
}

/// Tracks the shelf shortcut's asynchronous Finder selection read. Every press
/// takes a new ticket, and a later press, clearing the Shelf or turning it off
/// retires the older one, so a slow Finder or a permission prompt answering late
/// can neither add a stale selection nor toggle the Shelf after the fact.
struct ShelfShortcutSelectionRequests {
    enum Outcome: Equatable {
        case discard
        case toggle
        case add([URL])
    }

    private var lastTicket: UInt64 = 0
    private var pendingTicket: UInt64?

    var hasPending: Bool { pendingTicket != nil }

    mutating func begin() -> UInt64 {
        lastTicket &+= 1
        pendingTicket = lastTicket
        return lastTicket
    }

    mutating func invalidate() {
        pendingTicket = nil
    }

    /// Settles a reply once. `stillAllowed` is the feature state rechecked when
    /// the reply arrives, not the state from when the shortcut was pressed.
    /// Files the shelf already holds are left out, so pressing the shortcut
    /// again on the same selection toggles the shelf instead of shelving the
    /// same files twice. Finder stays in front while the shelf is up, so that
    /// second press is the ordinary way to close it.
    mutating func resolve(_ ticket: UInt64, urls: [URL], stillAllowed: Bool,
                          shelvedPaths: Set<String> = []) -> Outcome {
        guard ticket == pendingTicket else { return .discard }
        pendingTicket = nil
        guard stillAllowed else { return .discard }
        let fresh = urls.filter { !shelvedPaths.contains($0.standardizedFileURL.path) }
        return fresh.isEmpty ? .toggle : .add(fresh)
    }
}

/// Shared by the mouse monitor and watchdog. A new gesture starts tracking
/// even when its first observed event is a drag and its mouse-down was missed.
enum ShelfDragGesture {
    case idle, tracking, openedWithShift

    /// A press opens once. Check the pasteboard only for a pending press.
    mutating func shouldOpenWithShift(shiftDown: Bool, contentDrag: () -> Bool) -> Bool {
        guard self != .idle else { return false }
        guard shiftDown else {
            self = .tracking
            return false
        }
        guard self == .tracking, contentDrag() else { return false }
        self = .openedWithShift
        return true
    }
}

/// A Shelf item reduced to what revealing needs: identity and nesting. A pure
/// stand-in for the service's item tree, like ShelfEdgeScreen is for NSScreen,
/// so the rules below stay in the unit harness.
struct ShelfRevealNode: Equatable {
    let id: UUID
    let children: [ShelfRevealNode]

    init(id: UUID, children: [ShelfRevealNode] = []) {
        self.id = id
        self.children = children
    }
}

enum ShelfRevealSupport {
    /// The item the Shelf should scroll to when `target` is added. A merged
    /// file becomes a child of a pile, and a collapsed pile draws no tile for
    /// its children, so the answer is the deepest ancestor that is drawn:
    /// the item itself when every ancestor is expanded, the outermost
    /// collapsed pile otherwise, and nothing when the id is not on the shelf.
    static func visibleAncestorID(of target: UUID,
                                  in nodes: [ShelfRevealNode],
                                  expanded: Set<UUID>) -> UUID? {
        for node in nodes {
            if node.id == target { return node.id }
            guard !node.children.isEmpty else { continue }
            guard let deeper = visibleAncestorID(of: target,
                                                 in: node.children,
                                                 expanded: expanded) else { continue }
            return expanded.contains(node.id) ? deeper : node.id
        }
        return nil
    }

    /// Whether this add is one the Shelf hasn't already scrolled to. Keyed
    /// on the add serial rather than the resolved target: the target alone
    /// changes when a pile is expanded or collapsed with nothing added,
    /// and repeats when two files land in the same collapsed pile back to
    /// back, either of which would misfire a target-keyed dedup.
    static func shouldReveal(serial: Int, lastHonored: Int?) -> Bool {
        serial != lastHonored
    }
}

enum ShelfTileLayout {
    /// How many tile columns fit a given width, never fewer than one so a
    /// narrow panel still lays out.
    static func columnCount(contentWidth: CGFloat,
                            tileWidth: CGFloat,
                            spacing: CGFloat,
                            inset: CGFloat) -> Int {
        let usable = contentWidth - inset * 2 + spacing
        return max(1, Int(usable / (tileWidth + spacing)))
    }

    /// How many tile rows fit a given height, for a strip that flows sideways.
    static func rowCount(contentHeight: CGFloat,
                         tileHeight: CGFloat,
                         spacing: CGFloat,
                         inset: CGFloat) -> Int {
        let usable = contentHeight - inset * 2 + spacing
        return max(1, Int(usable / (tileHeight + spacing)))
    }

    /// Where the tile at `index` sits when tiles fill each column top to
    /// bottom and continue to the right.
    static func sidewaysTileFrame(index: Int,
                                  rows: Int,
                                  tileSize: CGSize,
                                  spacing: CGFloat,
                                  inset: CGFloat,
                                  mirroredIn contentWidth: CGFloat? = nil) -> CGRect {
        let safeRows = max(1, rows)
        let column = index / safeRows
        let row = index % safeRows
        let stride = tileSize.width + spacing
        let x = contentWidth.map { $0 - inset - tileSize.width - CGFloat(column) * stride }
            ?? (inset + CGFloat(column) * stride)
        return CGRect(x: x,
                      y: inset + CGFloat(row) * (tileSize.height + spacing),
                      width: tileSize.width,
                      height: tileSize.height)
    }

    /// The document size for a sideways strip: wide enough for every column
    /// and tall enough for every row, and never smaller than the visible area.
    static func sidewaysDocumentSize(itemCount: Int,
                                     rows: Int,
                                     visibleSize: CGSize,
                                     tileSize: CGSize,
                                     spacing: CGFloat,
                                     inset: CGFloat) -> CGSize {
        let safeRows = max(1, rows)
        let columns = max(1, Int(ceil(Double(itemCount) / Double(safeRows))))
        let filledRows = min(safeRows, max(1, itemCount))
        let width = inset * 2 + CGFloat(columns) * tileSize.width + CGFloat(columns - 1) * spacing
        let height = inset * 2 + CGFloat(filledRows) * tileSize.height + CGFloat(filledRows - 1) * spacing
        return CGSize(width: max(width, visibleSize.width), height: max(height, visibleSize.height))
    }

    /// Where the tile at `index` sits in the flipped document view.
    ///
    /// These are absolute frames in an AppKit document view, so nothing mirrors
    /// them on its own. `mirroredIn` measures each column in from the trailing
    /// edge of that width, which leaves the width a short row cannot fill on
    /// the side a right-to-left reader ends on. Reversing the column index
    /// instead would keep that leftover on the right, the mirror of what the
    /// grid should do, so the content width is required to mirror at all.
    static func tileFrame(index: Int,
                          columns: Int,
                          tileSize: CGSize,
                          spacing: CGFloat,
                          inset: CGFloat,
                          mirroredIn contentWidth: CGFloat? = nil) -> CGRect {
        let safeColumns = max(1, columns)
        let column = index % safeColumns
        let row = index / safeColumns
        let stride = tileSize.width + spacing
        let x = contentWidth.map { $0 - inset - tileSize.width - CGFloat(column) * stride }
            ?? (inset + CGFloat(column) * stride)
        return CGRect(x: x,
                      y: inset + CGFloat(row) * (tileSize.height + spacing),
                      width: tileSize.width,
                      height: tileSize.height)
    }
}

/// What a finished tile click does, once a drag has been ruled out.
enum ShelfTileClickAction: Equatable {
    case openFile
    case toggleBatchExpansion
    case extendSelection
    case toggleSelection
    case ignore
}

enum ShelfInteractionSupport {
    static let fileClickModifiers: NSEvent.ModifierFlags = [.shift, .control, .command, .option, .function]

    /// Only a plain second click opens a file. Later clicks leave the
    /// selection intact. Piles, notes and links keep their own gestures.
    static func tileClickAction(clickCount: Int,
                                isBatch: Bool,
                                holdsFile: Bool,
                                modifiers: NSEvent.ModifierFlags) -> ShelfTileClickAction {
        if isBatch, clickCount >= 2 { return .toggleBatchExpansion }
        if modifiers.contains(.shift) { return .extendSelection }
        if holdsFile, modifiers.isDisjoint(with: fileClickModifiers) {
            switch clickCount {
            case 2: return .openFile
            case 3...: return .ignore
            default: break
            }
        }
        return .toggleSelection
    }

    /// App exclusions only suppress automatic Shelf appearances. A deliberate
    /// shortcut or "Open now" action remains an escape hatch everywhere.
    static func allowsAutomaticOpen(sourceBundleIdentifier: String?,
                                    excludedBundleIdentifiers: Set<String>) -> Bool {
        guard let sourceBundleIdentifier, !sourceBundleIdentifier.isEmpty else { return true }
        return !excludedBundleIdentifiers.contains(sourceBundleIdentifier)
    }

    /// Whether the gesture in flight drags real content, as opposed to moving
    /// or resizing a window. The drag pasteboard retains the previous drag's
    /// items indefinitely, so retained content alone proves nothing: only a
    /// change-count bump during the current gesture makes it current. Dock
    /// stacks can publish the contents before the mouse-down is seen, so a
    /// gesture in the Dock counts from the end of the previous gesture
    /// instead. It still needs a bump, so holding or dragging a Dock icon over
    /// content an earlier drag left behind is not a content drag (#2212).
    /// Either way the pasteboard must hold something the Shelf can keep; the
    /// check stays lazy because most dragged events resolve on the cheap
    /// change count alone.
    static func isContentDrag(gestureChangeCount: Int,
                              restingChangeCount: Int,
                              changeCount: Int,
                              beganInDock: Bool,
                              hasDroppableContent: () -> Bool) -> Bool {
        let baseline = beganInDock ? restingChangeCount : gestureChangeCount
        guard changeCount != baseline else { return false }
        return hasDroppableContent()
    }

    /// A successful drag that really left the Shelf can dismiss it. Cancelled
    /// drags and internal merges never do, and pinning always wins.
    static func shouldCloseAfterDrag(dropAccepted: Bool,
                                     draggedItemCount: Int,
                                     closeAfterDrop: Bool,
                                     pinned: Bool) -> Bool {
        dropAccepted && draggedItemCount > 0 && closeAfterDrop && !pinned
    }

    /// Keeping an item after it was dragged out is safe only when the source
    /// offers copy semantics; the live AppKit source uses this preference to
    /// avoid a target moving the underlying file away from its persisted URL.
    static func shouldRemoveAfterDrag(dropAccepted: Bool,
                                      draggedItemCount: Int,
                                      removeAfterDrop: Bool) -> Bool {
        dropAccepted && draggedItemCount > 0 && removeAfterDrop
    }

    /// The dragged tiles that may leave the Shelf after a drop. A pinned item,
    /// or anything inside a pinned pile, is reused across sessions and stays.
    static func removableAfterDrag(_ draggedIDs: [UUID], protectedIDs: Set<UUID>) -> [UUID] {
        draggedIDs.filter { !protectedIDs.contains($0) }
    }

    /// A pinned item is dragged out again and again, so a destination must
    /// never be offered a move: it would take the file away from the Shelf.
    /// Package contents belong to their owning app and must stay in place too.
    static func offersMoveOutside(removeAfterDrop: Bool, dragIncludesPinned: Bool,
                                  dragIncludesPackageContent: Bool) -> Bool {
        removeAfterDrop && !dragIncludesPinned && !dragIncludesPackageContent
    }

    /// Only ancestors count: a whole package or a symlink itself can move.
    /// Resolve the parent so a directory symlink cannot hide package contents.
    static func isInsidePackage(_ url: URL, isPackage: (URL) -> Bool) -> Bool {
        var directory = url.standardizedFileURL.deletingLastPathComponent().resolvingSymlinksInPath()
        while directory.path != "/", !directory.path.isEmpty {
            if isPackage(directory) { return true }
            directory = directory.deletingLastPathComponent()
        }
        return false
    }

    /// The picture a tile menu can open in the screenshot editor. The editor
    /// takes one picture, so the menu must act on a single image file.
    static func editableImage(in urls: [URL]) -> URL? {
        guard urls.count == 1, let url = urls.first,
              UTType(filenameExtension: url.pathExtension.lowercased())?.conforms(to: .image) == true
        else { return nil }
        return url
    }
}

/// NSWorkspace's public Objective-C entry point takes an NSURL. Its Swift
/// overlay takes URL, which can turn a file reference back into a path.
@objc protocol ShelfWorkspaceOpening {
    func openURL(_ reference: NSURL, configuration: NSWorkspace.OpenConfiguration,
                 completionHandler: ((NSRunningApplication?, Error?) -> Void)?)
    func openURLs(_ references: NSArray, withApplicationAtURL application: NSURL,
                  configuration: NSWorkspace.OpenConfiguration,
                  completionHandler: ((NSRunningApplication?, Error?) -> Void)?)
    func activateFileViewerSelectingURLs(_ references: NSArray)
}

/// The one answer to "is this shelf file still there?", shared by the drag
/// path and the Open/Reveal/Share actions. Everything here touches the file
/// system, so callers run it on their own queue and never on the main thread.
enum ShelfFileResolution {
    /// A file tile asking to be resolved.
    struct Candidate: Hashable {
        let id: UUID
        let url: URL
        let bookmark: Data?

        init(id: UUID, url: URL, bookmark: Data? = nil) {
            self.id = id
            self.url = url
            self.bookmark = bookmark
        }

        init(shelving url: URL) {
            self.init(id: UUID(), url: url, bookmark: ShelfFileResolution.bookmark(for: url))
        }

        /// Run on the resolution queue. A path can be occupied again even
        /// when the tile and its bookmark haven't changed.
        func openingURL(in result: Result) -> NSURL? {
            guard let file = result.file(for: id) else { return nil }
            if lacksVolumeIdentity, file.url.path == url.path {
                return ShelfFileResolution.fileReference(to: file.url)
            }
            return verifiedReference(to: file.url, refreshed: file.bookmark)
        }

        /// A saved path can be reused before the next gesture, including
        /// after a successful rename. Keep path-only items usable for drags.
        fileprivate var hasSavedIdentity: Bool {
            guard let saved = savedIdentity else { return false }
            return saved.volumeUUIDString != nil && saved.creationDate != nil
        }

        /// Some shared drives report no volume ID or creation date. Their
        /// bookmarks are valid, but only the saved path can name the file.
        fileprivate var lacksVolumeIdentity: Bool {
            savedIdentity != nil && !hasSavedIdentity
        }

        private var savedIdentity: URLResourceValues? {
            bookmark.flatMap {
                URL.resourceValues(forKeys: [.volumeUUIDStringKey, .creationDateKey], fromBookmarkData: $0)
            }
        }

        /// Every consumer that can update the tile must verify the move,
        /// including actions that never open the file themselves.
        fileprivate func verifiedReference(to target: URL, refreshed: Data? = nil) -> NSURL? {
            verifiedFile(at: target, refreshed: refreshed)?.reference
        }

        /// Some editors implement a save by deleting the old document and
        /// writing a new one. The same sequence can leave an unrelated file.
        /// Only an explicit Open can offer to bind this specific replacement.
        func replacementForConfirmation() -> File? {
            guard hasSavedIdentity,
                  let proposed = verifiedFile(at: url, allowReplacement: true), proposed.savedOver,
                  let bookmark = ShelfFileResolution.bookmark(for: URL(filePath: url.path)),
                  let current = Candidate(id: id, url: url, bookmark: bookmark).verifiedFile(at: url),
                  !current.savedOver, current.reference == proposed.reference else { return nil }
            return File(id: id, url: url, healed: true, bookmark: bookmark, reference: current.reference)
        }

        /// `savedOver` means the tile's path holds a newer save of the same
        /// document, so its bookmark names a file that is no longer there.
        fileprivate func verifiedFile(at target: URL, refreshed: Data? = nil,
                                      allowReplacement: Bool = false) -> (reference: NSURL, savedOver: Bool)? {
            let keys = ShelfFileResolution.identityKeys
            guard let bookmark, let reference = ShelfFileResolution.fileReference(to: target),
                  let current = try? reference.resourceValues(forKeys: Array(keys)) else { return nil }

            func isOriginal(_ data: Data, _ saved: URLResourceValues) -> Bool {
                guard current[.creationDateKey] as? Date == saved.creationDate else { return false }
                if let identifier = saved.fileIdentifier ?? ShelfFileResolution.legacyFileIdentifier(in: data) {
                    return identifier == (current[.fileIdentifierKey] as? NSNumber)?.uint64Value
                }
                // Older bookmarks lack an explicit file ID. Foundation can
                // return the new occupant of the original path as stale.
                var stale = false
                guard let resolved = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                              relativeTo: nil, bookmarkDataIsStale: &stale),
                      ShelfFileResolution.fileReference(to: resolved) == reference else { return false }
                // Restore can already have followed a rename. A stale
                // bookmark pointing to the same old path is ambiguous.
                if stale {
                    guard let originalPath = saved.path, originalPath != resolved.path else { return false }
                }
                return true
            }

            /// A safe save can preserve the creation date, but so can a
            /// different document. Check where the original went first.
            func isSavedOver(_ saved: URLResourceValues, _ data: Data) -> Bool {
                guard target.path == url.path else { return false }
                let identifier = saved.fileIdentifier ?? ShelfFileResolution.legacyFileIdentifier(in: data)
                let currentID = (current[.fileIdentifierKey] as? NSNumber)?.uint64Value
                // Setting an older modification date can move creation back.
                if let identifier, identifier == currentID { return true }
                var info = stat()
                guard saved.isRegularFile != false, saved.isDirectory != true,
                      saved.isSymbolicLink != true, current[.isRegularFileKey] as? Bool == true,
                      lstat(target.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                      info.st_ino == currentID else { return false }
                switch ShelfFileResolution.whereabouts(of: identifier, onVolumeOf: target) {
                case .gone, .unsupported:
                    if let document = saved.documentIdentifier, document > 0 {
                        return document == (current[.documentIdentifierKey] as? NSNumber)?.intValue || allowReplacement
                    }
                    // A coordinated save can carry both original timestamps
                    // across the replacement even without a document ID.
                    if let added = saved.addedToDirectoryDate,
                       added == current[.addedToDirectoryDateKey] as? Date,
                       saved.creationDate == current[.creationDateKey] as? Date { return true }
                    return allowReplacement
                case let .found(path):
                    return allowReplacement && ShelfFileResolution.isBackup(path, of: target)
                case .unknown:
                    return false
                }
            }

            /// Whether the bookmark names this file, and if so whether the
            /// file is a newer save. Nil for a different file.
            func savedOver(_ data: Data) -> Bool? {
                guard let saved = URL.resourceValues(forKeys: keys.union([.pathKey]), fromBookmarkData: data),
                      saved.creationDate != nil, let volume = saved.volumeUUIDString,
                      current[.volumeUUIDStringKey] as? String == volume else { return nil }
                if isOriginal(data, saved) { return false }
                return isSavedOver(saved, data) ? true : nil
            }

            guard let replaced = savedOver(bookmark) else { return nil }
            // A temporary replacement may have occupied the new path when
            // resolution made the bookmark that will be saved with the tile.
            if let refreshed, refreshed != bookmark, savedOver(refreshed) == nil { return nil }
            return (reference, replaced)
        }
    }

    static func isAbsolutePath(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.utf8.contains(0)
    }

    /// A remote URL can have the same path as a local document. Mounted
    /// shares still use local file URLs.
    static func isLocalFile(_ url: URL) -> Bool {
        guard url.isFileURL, url.path.hasPrefix("/"),
              url.query(percentEncoded: true) == nil, url.fragment(percentEncoded: true) == nil else { return false }
        // An invalid host, user or port can look absent after decoding.
        // Only an empty authority or localhost may precede the local path.
        let resource = url.absoluteString.dropFirst("file:".count)
        if resource.hasPrefix("//") {
            let authority = resource.dropFirst(2).prefix { $0 != "/" }
            guard authority.isEmpty || authority == "localhost" else { return false }
        }
        // URL.path preserves encoded NUL and slash as literal filename text.
        let encoded = url.path(percentEncoded: true)
        guard let decoded = encoded.removingPercentEncoding else { return false }
        return !decoded.utf8.contains(0) && !encoded.contains("%2F") && !encoded.contains("%2f")
    }

    /// Keep the native reference intact from the identity check to NSWorkspace.
    private static func fileReference(to url: URL) -> NSURL? {
        guard isLocalFile(url) else { return nil }
        // The URL held by the tile can cache an earlier occupant's file ID.
        let fresh = URL(filePath: url.path, directoryHint: .inferFromPath)
        guard let reference = CFURLCreateFileReferenceURL(nil, fresh as CFURL, nil)?.takeRetainedValue(),
              CFURLIsFileReferenceURL(reference) else { return nil }
        return reference as NSURL
    }

    /// Where a volume keeps a file now, looked up by its ID.
    private enum Whereabouts {
        case found(path: String)
        case gone
        /// ExFAT, FAT and shared drives cannot look files up by ID. Their
        /// IDs also change when a document is saved.
        case unsupported
        case unknown
    }

    private static func whereabouts(of identifier: UInt64?, onVolumeOf url: URL) -> Whereabouts {
        var volume = statfs()
        guard statfs(url.path, &volume) == 0 else { return .unknown }
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        // Bookmarks from volumes without lookup can have no ID at all.
        guard fsgetpath(&path, path.count, &volume.f_fsid, identifier ?? 0) < 0 else {
            return identifier == nil ? .unknown : .found(path: String(cString: path))
        }
        switch errno {
        case ENOENT: return identifier == nil ? .unknown : .gone
        case ENOTSUP: return .unsupported
        default: return .unknown
        }
    }

    /// Bookmarks made before the Shelf asked for the file ID still carry it
    /// under the key Foundation uses for itself.
    private static func legacyFileIdentifier(in bookmark: Data) -> UInt64? {
        let key = URLResourceKey("_NSURLFileIDKey")
        return (NSURL.resourceValues(forKeys: [key], fromBookmarkData: bookmark)?[key] as? NSNumber)?.uint64Value
    }

    /// Some editors rename the old version beside the document and write a
    /// new file, such as `notes.txt~` or `notes.txt.bak`.
    private static func isBackup(_ path: String, of document: URL) -> Bool {
        let backup = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let folder = document.deletingLastPathComponent().resolvingSymlinksInPath()
        let name = document.lastPathComponent
        guard backup.deletingLastPathComponent().path == folder.path else { return false }
        return backup.lastPathComponent == name + "~" || backup.lastPathComponent == name + ".bak"
    }

    private static let identityKeys: Set<URLResourceKey> = [
        .fileIdentifierKey, .volumeUUIDStringKey, .creationDateKey, .addedToDirectoryDateKey,
        .documentIdentifierKey, .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey
    ]

    /// Include the file ID in the existing bookmark read at intake. A
    /// provider without these keys can still supply a normal drag bookmark.
    static func bookmark(for url: URL) -> Data? {
        guard isLocalFile(url) else { return nil }
        return (try? url.bookmarkData(includingResourceValuesForKeys: identityKeys)) ?? (try? url.bookmarkData())
    }

    /// A candidate that is still alive, possibly under a new path when its
    /// bookmark found it again after a move or rename.
    struct File: Equatable {
        let id: UUID
        let url: URL
        /// Also true when the document was saved over at the same path.
        let healed: Bool
        /// Fresh bookmark for a healed file; nil when the tile is unchanged.
        let bookmark: Data?
        /// Bound while resolving this leaf, before the next provider can stall.
        var reference: NSURL?

        /// A tile saved over in place keeps its title, which is not always
        /// the file name. One found under another path takes the new name.
        func title(replacing title: String, at path: URL?) -> String {
            url == path ? title : url.lastPathComponent
        }
    }

    struct Result {
        var living: [File] = []
        /// Files that are gone for good: their volume is mounted, so waiting
        /// will not bring them back.
        var missingIDs: [UUID] = []
        /// A drag of any living file inside a package must stay copy-only.
        var containsPackageContent = false
        /// The gesture was cancelled: nothing is living and no action may run.
        var cancelled = false

        var livingURLs: [URL] { living.map(\.url) }

        func file(for id: UUID) -> File? { living.first { $0.id == id } }
    }

    /// Whether the process can actually see a path. `fileExists(atPath:)`
    /// answers false for a permission error as readily as for a missing file,
    /// which would let an unreadable parent retire a tile that still exists.
    enum Presence: Equatable {
        case present
        /// The path itself is gone: the only answer that may retire a tile.
        case absent
        /// A permission, provider or I/O error: keep the tile and retry later.
        case unknown
    }

    static func presence(ofPath path: String) -> Presence {
        do {
            return try URL(fileURLWithPath: path).checkResourceIsReachable() ? .present : .absent
        } catch {
            let error = error as NSError
            let isNoSuchFile = error.domain == NSCocoaErrorDomain
                && (error.code == NSFileReadNoSuchFileError || error.code == NSFileNoSuchFileError)
            return isNoSuchFile ? .absent : .unknown
        }
    }

    static func isPackage(_ url: URL) -> Bool {
        // Unknown ancestry is copy-only; a later gesture retries it.
        (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? true
    }

    /// A file that is gone and whose volume is not merely unmounted. A volume
    /// under /Volumes that is absent right now keeps its files: the drive may
    /// come back, and retiring them would lose them for good. A root that
    /// cannot be checked is not proof that the drive is mounted either.
    static func isMissingForever(_ url: URL,
                                 presence: (String) -> Presence = presence(ofPath:)) -> Bool {
        guard let volumeRoot = ShelfPersistenceSupport.unmountedVolumeRoot(of: url.path) else {
            return true
        }
        return presence(volumeRoot) == .present
    }

    /// Resolve every candidate in order. `isCancelled` is checked between
    /// files so a cancelled gesture stops touching a slow or network volume
    /// and returns an empty result no caller may act on.
    static func resolve(_ candidates: [Candidate],
                        wantsPackageContent: Bool = false,
                        bindMenuFiles: Bool = false,
                        presence: (String) -> Presence = presence(ofPath:),
                        isPackageAt: (URL) -> Bool = isPackage,
                        resolveBookmark: (Data) -> String? = ShelfPersistenceSupport.resolvedBookmarkPath,
                        isCancelled: () -> Bool = { false }) -> Result {
        var result = Result()
        var packageFlags: [URL: Bool] = [:]
        func notePackageContent(_ url: URL) {
            guard wantsPackageContent, !result.containsPackageContent else { return }
            result.containsPackageContent = ShelfInteractionSupport.isInsidePackage(url) { ancestor in
                if let flag = packageFlags[ancestor] { return flag }
                let flag = isPackageAt(ancestor)
                packageFlags[ancestor] = flag
                return flag
            }
        }
        func retireIfMissingForever(_ url: URL, _ id: UUID) {
            guard isMissingForever(url, presence: presence) else { return }
            result.missingIDs.append(id)
        }
        for candidate in candidates {
            if isCancelled() { return Result(cancelled: true) }
            guard isLocalFile(candidate.url) else { continue }
            // With no saved identity the first lookup defines the gesture's
            // file. Even the presence check can outlive a rename on a slow provider.
            let pathOnlyReference = bindMenuFiles && (candidate.bookmark == nil || candidate.lacksVolumeIdentity)
                ? fileReference(to: candidate.url) : nil
            let current = presence(candidate.url.path)
            if current == .present {
                var reference = pathOnlyReference
                var renewed: Data?
                if reference == nil, bindMenuFiles || candidate.hasSavedIdentity {
                    guard let file = candidate.verifiedFile(at: candidate.url) else { continue }
                    reference = file.reference
                    if file.savedOver {
                        // Follow the new save from here on. The tile's URL
                        // can still cache the file ID it had before.
                        renewed = Self.bookmark(for: URL(filePath: candidate.url.path, directoryHint: .inferFromPath))
                        reference = candidate.verifiedReference(to: candidate.url, refreshed: renewed)
                        guard reference != nil else { continue }
                    }
                }
                result.living.append(File(id: candidate.id, url: candidate.url,
                                          healed: renewed != nil, bookmark: renewed, reference: reference))
                notePackageContent(candidate.url)
                continue
            }
            // A permission or provider error says nothing about the file, so
            // the candidate is neither retired nor healed from a bookmark that
            // may be pointing at the same unreadable path.
            guard current == .absent else { continue }
            // The path died; its bookmark gets one chance to find it again.
            guard let bookmark = candidate.bookmark,
                  let path = resolveBookmark(bookmark) else {
                retireIfMissingForever(candidate.url, candidate.id)
                continue
            }
            switch presence(path) {
            case .present:
                let healed = URL(fileURLWithPath: path)
                let refreshed = Self.bookmark(for: healed)
                // A replacement or an unverifiable move is not proof of deletion.
                guard let reference = candidate.verifiedReference(to: healed, refreshed: refreshed) else { continue }
                result.living.append(File(id: candidate.id, url: healed, healed: true,
                                          bookmark: refreshed ?? bookmark, reference: reference))
                notePackageContent(healed)
            case .unknown:
                // The bookmark names a file the process cannot read right
                // now; that is not proof the file is gone.
                continue
            case .absent:
                retireIfMissingForever(candidate.url, candidate.id)
            }
        }
        return isCancelled() ? Result(cancelled: true) : result
    }

    /// The same resolution on a background queue; completion runs there too.
    /// Cancelling the returned request stops the walk and delivers a
    /// cancelled (empty) result, so a late finish never acts.
    @discardableResult
    static func resolve(_ candidates: [Candidate], on queue: DispatchQueue,
                        wantsPackageContent: Bool = false,
                        bindMenuFiles: Bool = false,
                        presence: @escaping (String) -> Presence = presence(ofPath:),
                        isPackageAt: @escaping (URL) -> Bool = isPackage,
                        resolveBookmark: @escaping (Data) -> String? = ShelfPersistenceSupport.resolvedBookmarkPath,
                        isCancelled: @escaping () -> Bool = { false },
                        completion: @escaping (Result) -> Void) -> Cancellation {
        let cancellation = Cancellation()
        queue.async {
            completion(resolve(candidates, wantsPackageContent: wantsPackageContent, bindMenuFiles: bindMenuFiles,
                               presence: presence, isPackageAt: isPackageAt,
                               resolveBookmark: resolveBookmark,
                               isCancelled: { isCancelled() || cancellation.isCancelled }))
        }
        return cancellation
    }

    final class Cancellation {
        private let lock = NSLock()
        private var cancelled = false
        var isCancelled: Bool { lock.withLock { cancelled } }
        func cancel() { lock.withLock { cancelled = true } }
    }
}

/// Only the latest click may open a menu. A repeat on its original source
/// updates the event without starting another disk or application lookup.
struct ShelfContextMenuRequests<Key: Equatable, Event> {
    private var current: (key: Key, ticket: UUID, event: Event)?

    mutating func begin(_ event: Event, for key: Key) -> UUID? {
        if current?.key == key {
            current?.event = event
            return nil
        }
        let ticket = UUID()
        current = (key, ticket, event)
        return ticket
    }

    func owns(_ ticket: UUID) -> Bool { current?.ticket == ticket }

    mutating func finish(_ ticket: UUID) -> Event? {
        guard owns(ticket) else { return nil }
        defer { current = nil }
        return current?.event
    }
}

/// What an Open/Reveal/Share request will show once its files resolve. Two
/// requests for the same files share one walk only when they present the same
/// thing: right-clicking a tile and pressing the panel's share button while
/// the same files resolve are two actions, and both must still appear.
enum ShelfActionPresentation: Hashable {
    case openFile(ShelfFileResolution.Candidate)
    case contextMenu
    case shareSheet
    case mediaTools
}

/// One leaf an action will act on: its tile identity and, for a file, the path
/// it currently has. The path is part of the identity so a tile healed to a
/// new path during a walk is not mistaken for the request before it.
struct ShelfActionLeaf: Hashable {
    let id: UUID
    let path: String?
    var bookmark: Data? = nil
}

/// The complete identity of a pending action request. A right-click on one
/// tile must never receive the URLs resolved for another tile's selection, so
/// only a request with exactly these leaves and this presentation may join a
/// running walk.
struct ShelfActionRequest: Hashable {
    let presentation: ShelfActionPresentation
    let leaves: [ShelfActionLeaf]

    let source: ObjectIdentifier
    let generation: UUID?
    let selection: Set<UUID>

    init(presentation: ShelfActionPresentation, leaves: [ShelfActionLeaf], origin: ShelfActionOrigin,
         selection: Set<UUID> = []) {
        self.presentation = presentation
        self.leaves = leaves
        self.source = origin.identity
        self.generation = origin.generation
        self.selection = selection
    }
}

/// Which Open/Reveal/Share requests are already resolving. Requests are bound
/// to their own leaves and presentation: a request for other files or another
/// action starts its own walk instead of receiving someone else's URLs, while
/// a repeat of the same request is absorbed so its action presents once.
struct ShelfActionFlights<Key: Hashable> {
    private var running: Set<Key> = []

    var count: Int { running.count }

    /// True when the caller starts the walk and must keep its completion.
    /// False when this exact request is already resolving, whose one result is
    /// the presentation this repeat asked for.
    mutating func begin(_ key: Key) -> Bool {
        running.insert(key).inserted
    }

    mutating func finish(_ key: Key) {
        running.remove(key)
    }

    func isRunning(_ key: Key) -> Bool { running.contains(key) }
}

/// A retained panel can be ordered out and reopened with the same views.
protocol ShelfPresentationWindow: AnyObject {
    var shelfPresentationID: UUID { get }
}

struct ShelfActionOrigin {
    private weak var view: NSView?
    private weak var window: NSWindow?
    let identity: ObjectIdentifier
    let generation: UUID?

    init?(_ view: NSView?) {
        guard let view, let window = view.window,
              ShelfTilePresentation.isStillOnScreen(view: view, in: window) else { return nil }
        self.view = view
        self.window = window
        identity = ObjectIdentifier(view)
        generation = (window as? ShelfPresentationWindow)?.shelfPresentationID
    }

    var isCurrent: Bool {
        guard let view, let window, ShelfTilePresentation.isStillOnScreen(view: view, in: window) else { return false }
        return generation == (window as? ShelfPresentationWindow)?.shelfPresentationID
    }

    /// Selection may rebuild the tile between clicks in the same window.
    func sharesPresentation(with other: Self) -> Bool {
        window != nil && window === other.window && generation == other.generation
    }
}

/// Whether a delayed gesture may still run from a tile. Hiding the Shelf orders
/// its panel out and leaves the tiles attached to it, so a non-nil window alone
/// would let a menu or a drag appear over a shelf the user already closed.
enum ShelfTilePresentation {
    static func isStillOnScreen(view: NSView, in window: NSWindow?) -> Bool {
        guard let window, view.window === window, window.isVisible else { return false }
        return !view.isHiddenOrHasHiddenAncestor
    }
}

/// Paths describe the menu. Only the references captured before looking up
/// applications may be handed to a destination while the menu is tracking.
struct ShelfMenuFiles {
    let urls: [URL]
    private let references: [NSURL]
    let isCurrent: () -> Bool

    init(_ result: ShelfFileResolution.Result, isCurrent: @escaping () -> Bool) {
        let files = result.living.compactMap { file in file.reference.map { (file.url, $0) } }
        urls = files.map { $0.0 }
        references = files.map { $0.1 }
        self.isCurrent = isCurrent
    }

    var currentReferences: [NSURL] { isCurrent() ? references : [] }

    func open(using workspace: AnyObject, with application: URL? = nil) {
        guard isCurrent(), !references.isEmpty else { return }
        if let application {
            workspace.openURLs?(references as NSArray, withApplicationAtURL: application as NSURL,
                                configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        } else {
            for reference in references {
                workspace.openURL?(reference, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
            }
        }
    }

    func reveal(using workspace: AnyObject) {
        guard isCurrent(), !references.isEmpty else { return }
        workspace.activateFileViewerSelectingURLs?(references as NSArray)
    }
}

/// An application row the tile menu's Open With submenu offers. The display
/// name and the sized icon are read once while the menu is prepared, so
/// building the menu itself does not go back to the disk or Launch Services.
struct ShelfMenuApplication: Equatable {
    let url: URL
    let name: String
    /// A copy sized for the submenu and made off the main thread. Presentation
    /// assigns it as is, so a slow application bundle cannot stall the menu.
    let icon: NSImage?
}

/// Builds the application rows of the tile menu. Launch Services answers per
/// file, and each candidate's path, display name and icon is a system or disk
/// read, so callers run this off the main thread before the menu appears.
enum ShelfMenuSupport {
    /// The size every Open With row shows; the image is copied to it while the
    /// menu is prepared instead of resizing it during presentation.
    static let menuIconSize = NSSize(width: 16, height: 16)

    /// Only applications offered for every file, still on disk, each named
    /// once and sorted the way the submenu has always shown them. Icons are
    /// read only for the rows the limit keeps.
    static func commonApplications(for urls: [URL],
                                   applicationsFor: (URL) -> [URL] = {
                                       NSWorkspace.shared.urlsForApplications(toOpen: $0)
                                   },
                                   fileExists: (String) -> Bool = {
                                       FileManager.default.fileExists(atPath: $0)
                                   },
                                   displayName: (String) -> String = {
                                       FileManager.default.displayName(atPath: $0)
                                   },
                                   icon: (URL) -> NSImage? = {
                                       NSWorkspace.shared.icon(forFile: $0.path)
                                   },
                                   limit: Int = 40) -> [ShelfMenuApplication] {
        guard let first = urls.first else { return [] }
        var common = Set(applicationsFor(first))
        for url in urls.dropFirst() {
            common.formIntersection(applicationsFor(url))
        }
        let rows = common.filter { fileExists($0.path) }
            .map { (url: $0, name: displayName($0.path)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return rows.prefix(limit).map { row in
            ShelfMenuApplication(url: row.url, name: row.name,
                                 icon: sizedIcon(icon(row.url)))
        }
    }

    /// Launch Services may return a shared image, so resize a copy rather than
    /// the cached original; the copy is made on the preparation queue.
    private static func sizedIcon(_ image: NSImage?) -> NSImage? {
        guard let image else { return nil }
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = menuIconSize
        return copy
    }

    /// The same lookup on a background queue; completion runs there too.
    @discardableResult
    static func prepare(for urls: [URL], on queue: DispatchQueue,
                        applicationsFor: @escaping (URL) -> [URL] = {
                            NSWorkspace.shared.urlsForApplications(toOpen: $0)
                        },
                        fileExists: @escaping (String) -> Bool = {
                            FileManager.default.fileExists(atPath: $0)
                        },
                        displayName: @escaping (String) -> String = {
                            FileManager.default.displayName(atPath: $0)
                        },
                        icon: @escaping (URL) -> NSImage? = {
                            NSWorkspace.shared.icon(forFile: $0.path)
                        },
                        limit: Int = 40,
                        completion: @escaping ([ShelfMenuApplication]) -> Void) -> DispatchWorkItem {
        let work = DispatchWorkItem {
            completion(commonApplications(for: urls,
                                          applicationsFor: applicationsFor,
                                          fileExists: fileExists,
                                          displayName: displayName,
                                          icon: icon,
                                          limit: limit))
        }
        queue.async(execute: work)
        return work
    }
}

/// Types accepted by the native shelf drop targets.
enum ShelfPasteboardSupport {
    /// Orders a mixed drop by pasteboard position. Receivers follow the
    /// promised pasteboard items in order; a receiver without one goes last.
    static func mergedItemIndices(companionPositions: [Int], receiverIndices: [Int],
                                  promisePositions: [Int]) -> [Int] {
        let positions = companionPositions + receiverIndices.map { index in
            promisePositions.indices.contains(index) ? promisePositions[index] : Int.max
        }
        return positions.indices.sorted {
            positions[$0] == positions[$1] ? $0 < $1 : positions[$0] < positions[$1]
        }
    }

    static let filePromiseTypeIdentifiers: Set<String> = {
        var ids = Set(NSFilePromiseReceiver.readableDraggedTypes)
        ids.formUnion(["Apple files promise pasteboard type",
                       "com.apple.pasteboard.promised-file-url",
                       "com.apple.pasteboard.promised-file-content-type"])
        return ids
    }()

    private static let directDroppableTypes: Set<String> = [
        NSPasteboard.PasteboardType.fileURL.rawValue,
        NSPasteboard.PasteboardType.string.rawValue,
        NSPasteboard.PasteboardType.tiff.rawValue,
        NSPasteboard.PasteboardType.png.rawValue,
        UTType.gif.identifier,
        UTType.fileURL.identifier,
        UTType.image.identifier,
        UTType.url.identifier,
        UTType.text.identifier,
        UTType.plainText.identifier,
        "NSFilenamesPboardType",
        "NSURLPboardType"
    ]

    private static let supportedUTTypes: [UTType] = [
        .fileURL, .gif, .image, .url, .text, .plainText
    ]

    static func isFilePromiseType(_ rawValue: String) -> Bool {
        filePromiseTypeIdentifiers.contains(rawValue)
    }

    static func isDroppablePasteboardType(_ rawValue: String) -> Bool {
        if isFilePromiseType(rawValue) { return true }
        if directDroppableTypes.contains(rawValue) { return true }
        guard let utType = UTType(rawValue) else { return false }
        return supportedUTTypes.contains { utType.conforms(to: $0) }
    }

    /// A file wins over its alternate representations. Asking the source
    /// for a TIFF or text as well can block the drop on the main thread.
    static func copyForDrop(_ item: NSPasteboardItem) -> NSPasteboardItem {
        let copy = NSPasteboardItem()
        if item.types.contains(.fileURL), let raw = item.string(forType: .fileURL),
           let url = URL(string: raw, encodingInvalidCharacters: false),
           ShelfFileResolution.isLocalFile(url), copy.setString(raw, forType: .fileURL) {
            return copy
        }
        for type in item.types where isDroppablePasteboardType(type.rawValue)
            && !isFilePromiseType(type.rawValue) {
            if let data = item.data(forType: type) { copy.setData(data, forType: type) }
        }
        return copy
    }

    /// Only modern promises identify a single file. A legacy batch may
    /// advertise one type even when it will deliver several files.
    static func chromiumInlineImageType(itemTypes: [String], promisedTypes: [String]) -> String? {
        guard itemTypes.contains("org.chromium.chromium-initiated-drag"),
              itemTypes.contains("com.apple.pasteboard.promised-file-url"),
              itemTypes.contains("com.apple.pasteboard.promised-file-content-type"),
              !itemTypes.contains("Apple files promise pasteboard type"),
              !itemTypes.contains("public.file-url"),
              promisedTypes.count == 1, let type = promisedTypes.first,
              imageExtensions[type] != nil, itemTypes.contains(type) else { return nil }
        return type
    }

    private static let imageExtensions = [
        "public.png": ["png"], "public.jpeg": ["jpeg", "jpg", "jpe"],
        "org.webmproject.webp": ["webp"], "com.compuserve.gif": ["gif"]
    ]

    /// ImageIO can identify and even render a truncated image. Check the
    /// container boundaries as well as the actual format and a decoded frame.
    static func matchesInlineImage(_ data: Data, type: String) -> Bool {
        switch type {
        case "public.png":
            guard data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
                  data.suffix(12) == Data([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130]) else { return false }
        case "public.jpeg":
            guard data.starts(with: [0xff, 0xd8, 0xff]), data.suffix(2) == Data([0xff, 0xd9]) else { return false }
        case "org.webmproject.webp":
            guard data.starts(with: "RIFF".utf8), data.dropFirst(8).starts(with: "WEBP".utf8),
                  data.dropFirst(4).prefix(4).reversed().reduce(0, { $0 * 256 + Int($1) }) == data.count - 8
            else { return false }
        case "com.compuserve.gif":
            guard data.starts(with: "GIF87a".utf8) || data.starts(with: "GIF89a".utf8),
                  data.last == 0x3b else { return false }
        default: return false
        }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 32] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == type, CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as NSDictionary?,
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 40_000_000 / height,
              CGImageSourceCreateThumbnailAtIndex(source, 0, options) != nil else { return false }
        return CGImageSourceGetStatus(source) == .statusComplete
            && CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
    }

    /// Use the URL only for a display name. Split before decoding so an
    /// encoded slash cannot turn one component into a different path.
    static func inlineImageFileName(sourceURL: URL?, type: String, fallbackBase: String) -> String? {
        guard let extensions = imageExtensions[type], let preferred = extensions.first else { return nil }
        let fallback = "\(fallbackBase).\(preferred)"
        guard let sourceURL, let parts = URLComponents(url: sourceURL, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
              parts.host?.isEmpty == false, parts.user == nil, parts.password == nil,
              let name = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
                .last.flatMap({ String($0).removingPercentEncoding }),
              !name.isEmpty, name.utf8.count <= 200, !name.contains(".."),
              name == name.trimmingCharacters(in: CharacterSet(charactersIn: ". ")),
              name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0)
                  || " ._-+()[]@,".unicodeScalars.contains($0) }) else { return fallback }
        let suffix = (name as NSString).pathExtension.lowercased()
        if extensions.contains(suffix) { return name }
        let imageSuffix = imageExtensions.values.contains { $0.contains(suffix) }
            || ["bmp", "tif", "tiff", "avif", "heif", "heic", "svg"].contains(suffix)
        let base = imageSuffix ? (name as NSString).deletingPathExtension : name
        return "\(base).\(preferred)"
    }
}

/// A leaf item's kind, reduced to what the pile-breakdown tooltip needs. A
/// pure stand-in for ShelfService.Item's payload, like ShelfEdgeScreen is
/// for NSScreen, so this stays testable without depending on Item.
enum ShelfTooltipLeafKind {
    case image, file, note, link
}

/// How many leaves of each kind a pile holds, for its tooltip breakdown.
struct ShelfTooltipPileBreakdown: Equatable {
    var images = 0
    var files = 0
    var notes = 0
    var links = 0

    var total: Int { images + files + notes + links }
}

/// The localized words the pile breakdown needs (this app has no CLDR-style
/// pluralization, so each form is its own string): one for a count of one, one
/// for two through four where a language asks for it, and one for the rest.
/// The items count has no singular because a pile always holds two or more.
struct ShelfTooltipStrings {
    let itemsFormat: String
    let itemsFew: String
    let imageSingular: String
    let imageFew: String
    let imagePlural: String
    let fileSingular: String
    let fileFew: String
    let filePlural: String
    let noteSingular: String
    let noteFew: String
    let notePlural: String
    let linkSingular: String
    let linkFew: String
    let linkPlural: String
    /// How the language agrees a counted noun with its number.
    let agreement: CountAgreement

    /// The form a count asks for. Russian agrees by the number's last digits:
    /// one for 1, 21, 31 but not 11; the middle form for 2 through 4, 22
    /// through 24 but not 12 through 14; the last for everything else.
    /// Slovak reads the whole number instead, so only 1 and only 2 through 4
    /// leave the last form, and 21 and 22 stay with it.
    ///
    /// Arabic reads the last two digits, and its middle form is the ordinary
    /// plural: 3, 7, 103 and 110 ask for it, while 11 through 99 go back to the
    /// singular noun after the numeral. Two goes with them, since the dual is a
    /// word of its own and is not what follows a numeral.
    enum Form { case one, few, many }

    func form(for count: Int) -> Form {
        let magnitude = abs(count)
        switch agreement {
        case .oneAndMany:
            return magnitude == 1 ? .one : .many
        case .byWholeNumber:
            if magnitude == 1 { return .one }
            return (2...4).contains(magnitude) ? .few : .many
        case .byLastDigits:
            if (11...14).contains(magnitude % 100) { return .many }
            switch magnitude % 10 {
            case 1: return .one
            case 2, 3, 4: return .few
            default: return .many
            }
        case .byLastTwoDigits:
            if magnitude == 1 { return .one }
            return (3...10).contains(magnitude % 100) ? .few : .many
        }
    }
}

/// Whether a rebuilt sideways strip should jump back to the end its flow
/// starts from.
enum ShelfScrollStart {
    /// A clip view opens at x = 0 whatever the layout direction, while a
    /// mirrored grid draws its first column at the document's right edge. A
    /// mirrored strip therefore has to be sent to that edge, but only when the
    /// edge itself moved: on a direction flip, and for a mirrored strip also on
    /// a resize, since the distance from x = 0 to the end changes with the
    /// viewport.
    ///
    /// `lastRightToLeft` is nil for a rebuild that carries no memory of an
    /// earlier one, which is what a tile does after a merge lands on it. That
    /// rebuild knows nothing about where the reader had scrolled to, so it
    /// leaves the strip alone rather than yanking it to either end.
    static func shouldRealign(rightToLeft: Bool,
                              lastRightToLeft: Bool?,
                              contentSize: CGSize,
                              lastContentSize: CGSize?) -> Bool {
        guard let lastRightToLeft else { return false }
        if lastRightToLeft != rightToLeft { return true }
        return rightToLeft && lastContentSize != contentSize
    }

    /// Where the clip view belongs once it should realign.
    static func origin(rightToLeft: Bool, documentWidth: CGFloat, visibleWidth: CGFloat) -> CGFloat {
        rightToLeft ? max(0, documentWidth - visibleWidth) : 0
    }
}

enum ShelfTooltipSupport {
    /// Long enough to show a real paragraph, short enough that a huge paste
    /// doesn't produce an unusably huge tooltip.
    static let textCap = 500

    /// A file tile's tooltip: its name, and the system's own Kind string on
    /// a second line when one was found. A blank or missing kind (the file
    /// went away, or the lookup failed for any reason) is not worth
    /// surfacing as an error to someone just hovering, so it falls back to
    /// the name alone rather than showing a blank second line.
    static func text(forFileNamed title: String, resolvedKind: String?) -> String {
        guard let resolvedKind, !resolvedKind.isEmpty else { return title }
        return "\(title)\n\(resolvedKind)"
    }

    /// A text tile's tooltip: the full content, not the truncated preview
    /// the tile's own title already shows. Trimmed the same way the title
    /// preview is, since the stored payload keeps the original whitespace
    /// verbatim but that whitespace carries no identifying information.
    static func text(forText string: String, cap: Int = textCap) -> String {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > cap else { return trimmed }
        return String(trimmed.prefix(cap)) + "…"
    }

    /// A link tile's tooltip: the full URL. The tile's own title is only
    /// the host, so this is where the rest of it becomes visible. Capped
    /// the same way pasted text is: an unbroken query token can otherwise
    /// produce an unusably tall popover with no line breaks to wrap on.
    static func text(forLink url: URL, cap: Int = textCap) -> String {
        let string = url.absoluteString
        guard string.count > cap else { return string }
        return String(string.prefix(cap)) + "…"
    }

    /// Counts a pile's flattened leaves by kind.
    static func breakdown(of kinds: [ShelfTooltipLeafKind]) -> ShelfTooltipPileBreakdown {
        var result = ShelfTooltipPileBreakdown()
        for kind in kinds {
            switch kind {
            case .image: result.images += 1
            case .file: result.files += 1
            case .note: result.notes += 1
            case .link: result.links += 1
            }
        }
        return result
    }

    /// A pile's tooltip: the total, then a breakdown of only the kinds it
    /// actually has, each in the grammatically correct singular or plural
    /// form for its own count. A pile with nothing in it (should not occur
    /// in practice) still returns a plain string rather than crashing or
    /// leaving a dangling colon with nothing after it.
    static func text(forPile breakdown: ShelfTooltipPileBreakdown, strings: ShelfTooltipStrings) -> String {
        var parts: [String] = []
        func worded(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
            switch strings.form(for: count) {
            case .one: return String(format: one, count)
            case .few: return String(format: few, count)
            case .many: return String(format: many, count)
            }
        }
        if breakdown.images > 0 {
            parts.append(worded(breakdown.images,
                                strings.imageSingular, strings.imageFew, strings.imagePlural))
        }
        if breakdown.files > 0 {
            parts.append(worded(breakdown.files,
                                strings.fileSingular, strings.fileFew, strings.filePlural))
        }
        if breakdown.notes > 0 {
            parts.append(worded(breakdown.notes,
                                strings.noteSingular, strings.noteFew, strings.notePlural))
        }
        if breakdown.links > 0 {
            parts.append(worded(breakdown.links,
                                strings.linkSingular, strings.linkFew, strings.linkPlural))
        }
        // A pile always holds two or more, so the items count only ever needs
        // the middle form or the last one.
        let itemsText = strings.form(for: breakdown.total) == .few
            ? String(format: strings.itemsFew, breakdown.total)
            : String(format: strings.itemsFormat, breakdown.total)
        guard !parts.isEmpty else { return itemsText }
        return "\(itemsText): \(parts.joined(separator: ", "))"
    }
}

/// Which side of the screen a drag is being aimed at, for the "open near a
/// screen edge" trigger. Only left and right: top and bottom already belong
/// to the menu bar and the Dock, wherever it sits.
enum ShelfEdge: Equatable {
    case left, right
}

/// A resolved edge match: which side, and the screen it belongs to, kept
/// together so a later retreat check tests the same edge instead of
/// accidentally resolving a different screen's edge.
struct ShelfEdgeMatch: Equatable {
    let edge: ShelfEdge
    let screen: CGRect
}

/// A screen's physical frame paired with its visible frame (the physical
/// frame minus the menu bar and Dock), so `ShelfEdgeDragSupport.match` can
/// tell "near the physical edge" apart from "over the Dock's own reserved
/// space" when a Dock is mounted on the left or right. When nothing is
/// reserved there (Dock at the bottom or auto-hidden), `visibleFrame`'s
/// horizontal bounds equal `frame`'s and this carries no effect.
struct ShelfEdgeScreen: Equatable {
    let frame: CGRect
    let visibleFrame: CGRect
}

enum ShelfEdgeDragSupport {
    /// How close the pointer has to be to a screen's outer edge to count as
    /// heading for it.
    static let triggerDistance: CGFloat = 200
    /// Wider than the trigger distance on purpose: the boundary needs its
    /// own hysteresis, or hovering right at the edge would flicker between
    /// shown and retracted.
    static let retreatDistance: CGFloat = 330
    /// How long the pointer has to stay within the trigger distance before
    /// it counts as heading for the edge, so a fast pass through the zone
    /// (e.g. flicking the pointer past it on the way elsewhere) does not
    /// fire. `match`'s Dock-margin exclusion keeps parking on a Dock icon
    /// from triggering it at all; a slow approach through the rest of the
    /// zone before ever reaching the Dock can still dwell long enough to
    /// fire, the same as approaching any other point near the edge would.
    static let dwell: TimeInterval = 0.15

    /// The left or right edge of whichever screen the point is closest to,
    /// within `distance` of that edge, or nil when nothing qualifies. A
    /// seam shared by two adjacent displays never counts as either
    /// screen's own outer edge, so a drag crossing between displays there
    /// is never caught. A point resting inside a side-mounted Dock's own
    /// reserved margin (`frame` minus `visibleFrame`, horizontally) never
    /// counts either, so parking over a Dock icon to drop there doesn't
    /// also peek the shelf.
    static func match(at point: CGPoint, screens: [ShelfEdgeScreen], distance: CGFloat) -> ShelfEdgeMatch? {
        let ordered = screens.enumerated().sorted {
            distanceSquared(from: point, to: $0.element.frame) < distanceSquared(from: point, to: $1.element.frame)
        }
        for (index, screen) in ordered {
            let frame = screen.frame
            guard frame.width > 0, frame.height > 0,
                  point.x >= frame.minX - distance, point.x <= frame.maxX + distance,
                  point.y >= frame.minY - distance, point.y <= frame.maxY + distance
            else { continue }
            let others = screens.enumerated().compactMap { $0.offset == index ? nil : $0.element.frame }
            let nearLeft = point.x <= frame.minX + distance
                && point.x >= screen.visibleFrame.minX
                && !hasNeighbor(at: CGPoint(x: frame.minX - distance - 1, y: point.y), frames: others)
            if nearLeft { return ShelfEdgeMatch(edge: .left, screen: frame) }
            let nearRight = point.x >= frame.maxX - distance
                && point.x <= screen.visibleFrame.maxX
                && !hasNeighbor(at: CGPoint(x: frame.maxX + distance + 1, y: point.y), frames: others)
            if nearRight { return ShelfEdgeMatch(edge: .right, screen: frame) }
        }
        return nil
    }

    /// Whether the point is still within `distance` of the same edge and
    /// screen an earlier match resolved, without re-resolving which screen
    /// or edge is nearest now. Used to check retreat against the edge that
    /// is actually showing, not whichever edge happens to be closest.
    static func stillNear(_ match: ShelfEdgeMatch, point: CGPoint, distance: CGFloat) -> Bool {
        let withinHeight = point.y >= match.screen.minY - distance && point.y <= match.screen.maxY + distance
        guard withinHeight else { return false }
        switch match.edge {
        case .left: return point.x <= match.screen.minX + distance
        case .right: return point.x >= match.screen.maxX - distance
        }
    }

    /// Whether a dwell that began at `since` has lasted long enough, given
    /// the current time, to count as heading for the edge rather than
    /// passing near it.
    static func hasDwelled(since: TimeInterval, now: TimeInterval, required: TimeInterval = dwell) -> Bool {
        now - since >= required
    }

    private static func distanceSquared(from point: CGPoint, to frame: CGRect) -> CGFloat {
        let dx = max(frame.minX - point.x, 0, point.x - frame.maxX)
        let dy = max(frame.minY - point.y, 0, point.y - frame.maxY)
        return dx * dx + dy * dy
    }

    private static func hasNeighbor(at point: CGPoint, frames: [CGRect]) -> Bool {
        frames.contains { $0.insetBy(dx: -1, dy: -1).contains(point) }
    }
}

/// Where the menu bar drop zone docks the shelf.
enum ShelfDockPlacement: String {
    case menuBar, topCenter

    /// The Dynamic Island owns the top center of the screen while it is on,
    /// so the top center placement waits until it is off.
    static func current(in defaults: UserDefaults = .standard) -> Self {
        guard !NotchSupport.isEnabled(in: defaults),
              defaults.string(forKey: DefaultsKey.shelfDockPlacement) == Self.topCenter.rawValue
        else { return .menuBar }
        return .topCenter
    }

    /// The docked panel's frame: its top edge just below the menu bar, either
    /// centered under the icon or centered on the screen, clamped on screen.
    /// `safeTop` is the screen's `frame.maxY - safeAreaInsets.top`: with a
    /// hidden menu bar or in full screen the visible frame reaches the very top,
    /// which would put the centered badge behind the camera housing.
    func frame(size: CGSize, visible: CGRect, safeTop: CGFloat, anchor: CGRect?) -> CGRect {
        var x = self == .topCenter
            ? visible.midX - size.width / 2
            : anchor.map { $0.midX - size.width / 2 } ?? (visible.maxX - size.width - 12)
        x = min(max(visible.minX + 8, x), visible.maxX - size.width - 8)
        let top = self == .topCenter ? min(visible.maxY - 4, safeTop) : visible.maxY - 4
        return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }
}

enum ShelfDockDragSupport {
    /// How long the pointer has to stay within the collapsed pill trigger
    /// area before expanding into the full shelf card, so a fast pass
    /// across the menu bar does not fire unintentionally.
    static let dwell: TimeInterval = 0.15

    /// Margin around the collapsed pill and menu bar anchor that counts
    /// as aiming for the docked shelf.
    static let triggerMargin: CGFloat = 16

    /// Margin around the expanded card to keep it open while aiming for
    /// tiles or drop targets without jitter.
    static let retreatMargin: CGFloat = 32

    /// The hit target zone while the docked shelf is collapsed. Uses the
    /// pill frame when available, expanded by triggerMargin and unioned with
    /// the status item anchor in the menu bar.
    static func triggerFrame(pillFrame: CGRect?,
                             anchorFrame: CGRect?,
                             screenFrame: CGRect?) -> CGRect? {
        if let pillFrame, pillFrame.width > 0, pillFrame.height > 0 {
            let padded = pillFrame.insetBy(dx: -triggerMargin, dy: -triggerMargin)
            if let anchorFrame, anchorFrame.width > 0, anchorFrame.height > 0 {
                return padded.union(anchorFrame.insetBy(dx: -triggerMargin, dy: 0))
            }
            return padded
        }
        if let anchorFrame, anchorFrame.width > 0, anchorFrame.height > 0 {
            let fallbackHeight: CGFloat = 32
            let pillY = anchorFrame.minY - 4 - fallbackHeight
            let estimatedPill = CGRect(x: anchorFrame.midX - 36,
                                       y: pillY,
                                       width: 72,
                                       height: fallbackHeight)
            return estimatedPill.insetBy(dx: -triggerMargin, dy: -triggerMargin).union(anchorFrame)
        }
        return nil
    }

    /// Whether the pointer is inside the trigger zone (when collapsed)
    /// or inside the retreat zone (when expanded).
    static func isPointNearDock(point: CGPoint,
                                isProximate: Bool,
                                panelFrame: CGRect?,
                                anchorFrame: CGRect?,
                                screenFrame: CGRect?) -> Bool {
        if isProximate, let panelFrame, panelFrame.width > 0, panelFrame.height > 0 {
            return panelFrame.insetBy(dx: -retreatMargin, dy: -retreatMargin).contains(point)
        }
        guard let target = triggerFrame(pillFrame: panelFrame,
                                       anchorFrame: anchorFrame,
                                       screenFrame: screenFrame) else {
            return false
        }
        return target.contains(point)
    }

    /// Whether a dwell that began at `since` has lasted long enough to count
    /// as aiming to open the docked card.
    static func hasDwelled(since: TimeInterval, now: TimeInterval, required: TimeInterval = dwell) -> Bool {
        now - since >= required
    }
}

/// Persisted form of one shelf item, so the shelf survives relaunches (and app
/// updates, which relaunch the app). Payloads and titles are stored; icons and
/// image flags are rebuilt from the payload at load.
struct ShelfPersistedItem: Codable, Equatable {
    enum Kind: String, Codable {
        case file, text, link, batch
    }

    let id: UUID
    let kind: Kind
    let title: String
    var text: String?
    var url: String?
    var path: String?
    /// Lets a file item find its payload again after a move or rename. The
    /// field is optional on purpose: stores written before it decode fine,
    /// and older app versions simply ignore it.
    var bookmark: Data?
    var children: [ShelfPersistedItem]?

    /// Kept after a drag-out and a Clear all. Nil rather than false when
    /// unpinned, so the common case adds nothing to the saved blob.
    var pinned: Bool?

    /// A path-only record must remain path-only across every save and restore.
    var restoredFile: ShelfFileResolution.Candidate? {
        guard kind == .file, let path, ShelfFileResolution.isAbsolutePath(path) else { return nil }
        return .init(id: id, url: URL(fileURLWithPath: path), bookmark: bookmark)
    }

    init(id: UUID,
         kind: Kind,
         title: String,
         text: String? = nil,
         url: String? = nil,
         path: String? = nil,
         bookmark: Data? = nil,
         children: [ShelfPersistedItem]? = nil,
         pinned: Bool? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.text = text
        self.url = url
        self.path = path
        self.bookmark = bookmark
        self.children = children
        self.pinned = pinned == true ? true : nil
    }
}

// The custom decoder lives in an extension so the memberwise initializer
// stays synthesized. It tolerates blobs written by other versions: absent
// fields fall back to their defaults, and an unknown kind fails just this
// item, which the lossy array decode in `ShelfPersistenceSupport.load` then
// drops instead of losing the whole shelf.
extension ShelfPersistedItem {
    private enum CodingKeys: String, CodingKey {
        case id, kind, title, text, url, path, bookmark, children, pinned
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
                  kind: try container.decode(Kind.self, forKey: .kind),
                  title: try container.decodeIfPresent(String.self, forKey: .title) ?? "",
                  text: try container.decodeIfPresent(String.self, forKey: .text),
                  url: try container.decodeIfPresent(String.self, forKey: .url),
                  path: try container.decodeIfPresent(String.self, forKey: .path),
                  bookmark: try container.decodeIfPresent(Data.self, forKey: .bookmark),
                  children: try container.decodeIfPresent([FailableShelfPersistedItem].self, forKey: .children)?
                      .compactMap(\.value),
                  pinned: try container.decodeIfPresent(Bool.self, forKey: .pinned))
    }
}

private struct FailableShelfPersistedItem: Decodable {
    let value: ShelfPersistedItem?

    init(from decoder: Decoder) throws {
        value = try? ShelfPersistedItem(from: decoder)
    }
}

/// What the saved shelf blob turned out to be. The outcomes are kept apart
/// because they need opposite handling, and collapsing them into a plain
/// item list is what lets a decode failure pass for an empty shelf: writing
/// that empty list back and sweeping the payload files behind it turns one
/// bad blob into permanent loss.
enum ShelfStoreLoad: Equatable {
    /// No blob yet (first launch), or a blob that decoded whole — possibly to
    /// an empty list, which is a shelf the user emptied.
    case items([ShelfPersistedItem])
    /// A blob that decoded, but with entries this build could not read: an
    /// unknown kind written by a newer build, at the top level or inside a
    /// batch. Those entries still own payload files in the shelf's own
    /// directory, and the blob still points at them, so their files must
    /// survive to the launch that can read the store again.
    case partial([ShelfPersistedItem])
    /// A blob that is not a shelf list at all. Leave it, and the payload
    /// files it still references, alone until the next launch.
    case unreadable
}

enum ShelfPersistenceSupport {
    /// Ceilings so a stale or hand-edited blob cannot balloon startup: the
    /// shelf is a hand-curated surface, not an archive.
    static let maxLeaves = 200
    static let maxTextLength = 200_000
    static let maxDepth = 4

    /// The only way into the saved shelf. Callers get a case they have to
    /// answer for, so "the blob did not decode" cannot quietly become "the
    /// shelf is empty" the way decoding the array outright does. Entries are
    /// lossy on their own: one with an unknown kind or a missing required
    /// field drops itself instead of taking the rest with it, and a list that
    /// lost an entry that way comes back as `.partial`, not `.items`.
    static func load(_ data: Data?) -> ShelfStoreLoad {
        guard let data else { return .items([]) }
        guard let decoded = try? JSONDecoder().decode([FailableShelfPersistedItem].self,
                                                      from: data) else { return .unreadable }
        let items = decoded.compactMap(\.value)
        // A stored list where nothing survived is a shelf this build cannot
        // read (a downgrade past a format change), not one the user emptied.
        if !decoded.isEmpty, items.isEmpty { return .unreadable }
        // Counted rather than read off `decoded.count`: an entry can also drop
        // itself inside a batch, and its payload file is as real as a top-level
        // one's. The blob kept still points at every dropped entry's file.
        let stored = storedEntryCount(try? JSONSerialization.jsonObject(with: data))
        return stored == readEntryCount(items) ? .items(items) : .partial(items)
    }

    /// Entries the blob describes at every depth, readable or not.
    private static func storedEntryCount(_ json: Any?) -> Int {
        guard let entries = json as? [Any] else { return 0 }
        return entries.reduce(0) { total, entry in
            total + 1 + storedEntryCount((entry as? [String: Any])?["children"])
        }
    }

    /// Entries this build read at every depth.
    private static func readEntryCount(_ items: [ShelfPersistedItem]) -> Int {
        items.reduce(0) { $0 + 1 + readEntryCount($1.children ?? []) }
    }

    static func boundedLiveText(_ text: String) -> String? {
        let bounded = String(text.prefix(maxTextLength))
        guard !bounded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return bounded
    }

    static func canAdd(existingLeaves: Int, newLeaves: Int) -> Bool {
        existingLeaves >= 0 && newLeaves > 0 && existingLeaves <= maxLeaves - newLeaves
    }

    /// A stored attachment can have its own directory to preserve its name.
    /// Startup cleanup must keep that directory while a descendant is referenced.
    static func containsKeptFile(under path: String, keptPaths: Set<String>) -> Bool {
        let path = URL(fileURLWithPath: path).standardizedFileURL.path
        return keptPaths.contains(path) || keptPaths.contains { $0.hasPrefix(path + "/") }
    }

    /// A file another feature made for the shelf, written owner-only into its
    /// own folder in the store the way received promises are. It keeps its
    /// name beside another of the same name, and the startup sweep and
    /// `ShelfFilePromiseTransfer.discard` treat it like any received file.
    /// Anything but a plain file name is refused.
    static func writeGeneratedFile(_ data: Data, named name: String, in store: URL,
                                   container: URL? = PrivateFileStore.containerURL) -> URL? {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else { return nil }
        let directory = store.appendingPathComponent(UUID().uuidString, isDirectory: true)
        guard PrivateFileStore.createDirectory(at: directory, container: container) else { return nil }
        let url = directory.appendingPathComponent(name)
        guard PrivateFileStore.write(data, to: url) else {
            try? FileManager.default.removeItem(at: directory)
            return nil
        }
        return url
    }

    static func discardablePayloadPaths(candidatePaths: [String],
                                        referencedPaths: Set<String>) -> Set<String> {
        Set(candidatePaths).subtracting(referencedPaths)
    }

    static func needsPersistAfterRestore(restoredIsEmpty: Bool, liveItemCount: Int) -> Bool {
        restoredIsEmpty || liveItemCount > 0
    }

    /// Drops entries that can no longer be honored (missing files, empty text,
    /// invalid links) and mirrors the live shelf's batch rules: an emptied
    /// batch disappears and a single-child batch collapses to its child, the
    /// same way removing items from a live batch behaves.
    ///
    /// `fileExists` decides whether a file item survives. Callers must answer
    /// true for files on volumes that are merely NOT MOUNTED right now (see
    /// unmountedVolumeRoot): the app can launch at login before an external
    /// or network drive appears, and dropping those items would lose them
    /// permanently the moment the pruned list is saved back.
    ///
    /// `resolveBookmark` gives a dead path one chance to heal: a file moved
    /// or renamed behind the app's back is found again through its bookmark,
    /// and the entry keeps living under its new path and name.
    static func sanitized(_ items: [ShelfPersistedItem],
                          fileExists: (String) -> Bool,
                          resolveBookmark: (Data) -> String? = { _ in nil }) -> [ShelfPersistedItem] {
        var remainingLeaves = maxLeaves
        return sanitized(items, depth: 0, remainingLeaves: &remainingLeaves,
                         fileExists: fileExists, resolveBookmark: resolveBookmark)
    }

    /// For a path under /Volumes, the volume root directory that must exist
    /// for the file's absence to be meaningful; nil for boot-volume paths.
    static func unmountedVolumeRoot(of path: String) -> String? {
        let components = (path as NSString).pathComponents
        guard components.count > 2, components[0] == "/", components[1] == "Volumes" else {
            return nil
        }
        return "/Volumes/" + components[2]
    }

    /// Resolves a shelf bookmark without mounting drives or showing UI; nil
    /// when the file it names can no longer be found.
    static func resolvedBookmarkPath(_ bookmark: Data) -> String? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark,
                                 options: [.withoutUI, .withoutMounting],
                                 relativeTo: nil,
                                 bookmarkDataIsStale: &stale),
              ShelfFileResolution.isLocalFile(url) else { return nil }
        return url.path
    }

    private static func sanitized(_ items: [ShelfPersistedItem],
                                  depth: Int,
                                  remainingLeaves: inout Int,
                                  fileExists: (String) -> Bool,
                                  resolveBookmark: (Data) -> String?) -> [ShelfPersistedItem] {
        guard depth < maxDepth else { return [] }
        var result: [ShelfPersistedItem] = []
        for item in items {
            guard remainingLeaves > 0 else { break }
            switch item.kind {
            case .file:
                guard let path = item.path, ShelfFileResolution.isAbsolutePath(path) else { continue }
                var keptPath = path
                var keptTitle = item.title
                if !fileExists(path) {
                    guard let bookmark = item.bookmark,
                          let healed = resolveBookmark(bookmark),
                          fileExists(healed) else { continue }
                    // A race at the new path must leave the original record
                    // available for a later retry, including its pin and title.
                    if item.restoredFile?.verifiedReference(to: URL(fileURLWithPath: healed)) != nil {
                        keptPath = healed
                        keptTitle = (healed as NSString).lastPathComponent
                    }
                }
                remainingLeaves -= 1
                result.append(ShelfPersistedItem(id: item.id, kind: .file, title: keptTitle,
                                                 path: keptPath, bookmark: item.bookmark,
                                                 pinned: item.pinned))
            case .text:
                guard let text = item.text,
                      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                remainingLeaves -= 1
                result.append(ShelfPersistedItem(id: item.id, kind: .text, title: item.title,
                                                 text: String(text.prefix(maxTextLength)),
                                                 pinned: item.pinned))
            case .link:
                guard let raw = item.url, let url = URL(string: raw),
                      url.scheme != nil, !url.isFileURL else { continue }
                remainingLeaves -= 1
                result.append(ShelfPersistedItem(id: item.id, kind: .link, title: item.title, url: raw,
                                                 pinned: item.pinned))
            case .batch:
                let children = sanitized(item.children ?? [], depth: depth + 1,
                                         remainingLeaves: &remainingLeaves,
                                         fileExists: fileExists, resolveBookmark: resolveBookmark)
                if children.isEmpty { continue }
                if children.count == 1 {
                    // The survivor inherits the pile's pin, as it does live.
                    var survivor = children[0]
                    if item.pinned == true { survivor.pinned = true }
                    result.append(survivor)
                    continue
                }
                result.append(ShelfPersistedItem(id: item.id, kind: .batch, title: item.title,
                                                 children: children, pinned: item.pinned))
            }
        }
        return result
    }
}
