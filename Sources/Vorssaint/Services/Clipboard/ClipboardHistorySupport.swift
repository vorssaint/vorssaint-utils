// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// How the history window shows its entries: a list in a window that keeps
/// the size the user gives it, or a shelf of cards along the bottom of the
/// screen.
enum ClipboardHistoryLayout: String, CaseIterable {
    case cards
    case list

    /// A value this version does not know, such as one from a newer
    /// version, reads as the default.
    static func current(in defaults: UserDefaults = .standard) -> ClipboardHistoryLayout {
        defaults.string(forKey: DefaultsKey.clipboardHistoryLayout).flatMap(Self.init(rawValue:)) ?? .list
    }

    /// Cards run left to right, so a plain side arrow walks them. A list
    /// leaves the side arrows to the search field's caret.
    var sideArrowsMoveSelection: Bool { self == .cards }
}

enum ClipboardHistoryWindowSizing {
    static let compactDefault = NSSize(width: 560, height: 420)
    static let compactMinimum = NSSize(width: 560, height: 300)
    static let previewExtra = NSSize(width: 280, height: 80)
    /// The cards' shelf: a toolbar row over one row of cards with room for
    /// their shadows and selection ring.
    static let shelfHeight: CGFloat = 335

    static func minimumSize(preview: Bool) -> NSSize {
        NSSize(width: compactMinimum.width + (preview ? previewExtra.width : 0),
               height: compactMinimum.height + (preview ? previewExtra.height : 0))
    }

    static func contentSize(preview: Bool, savedWidth: Double, savedHeight: Double,
                            visibleFrame: NSRect) -> NSSize {
        let minimum = minimumSize(preview: preview)
        let width = savedWidth.isFinite && savedWidth >= compactMinimum.width
            ? CGFloat(savedWidth) : compactDefault.width
        let height = savedHeight.isFinite && savedHeight >= compactMinimum.height
            ? CGFloat(savedHeight) : compactDefault.height
        let requested = NSSize(width: width + (preview ? previewExtra.width : 0),
                               height: height + (preview ? previewExtra.height : 0))
        return constrainedSize(NSSize(width: max(minimum.width, requested.width),
                                      height: max(minimum.height, requested.height)),
                               visibleFrame: visibleFrame)
    }

    /// A small display takes precedence over the preferred minimum, both
    /// when opening the window and when dragging its resize handle.
    static func constrainedSize(_ size: NSSize, visibleFrame: NSRect) -> NSSize {
        NSSize(width: min(size.width, max(1, visibleFrame.width - 32)),
               height: min(size.height, max(1, visibleFrame.height - 32)))
    }

    static func savedCompactSize(from contentSize: NSSize, preview: Bool) -> NSSize? {
        let width = contentSize.width - (preview ? previewExtra.width : 0)
        let height = contentSize.height - (preview ? previewExtra.height : 0)
        guard width.isFinite, height.isFinite,
              width >= compactMinimum.width, height >= compactMinimum.height else { return nil }
        return NSSize(width: width, height: height)
    }
}

enum ClipboardHistoryWindowPlacement {
    static func restoredFrame(origin: NSPoint, visibleFrames: [NSRect],
                              size: (NSRect) -> NSSize) -> NSRect? {
        guard origin.x.isFinite, origin.y.isFinite else { return nil }
        var restored: NSRect?
        var largestOverlap: CGFloat = 0
        for visible in visibleFrames {
            let frame = NSRect(origin: origin, size: size(visible))
            let overlap = frame.intersection(visible)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            guard area > largestOverlap else { continue }
            largestOverlap = area
            restored = NSRect(x: max(visible.minX, min(origin.x, visible.maxX - frame.width)),
                              y: max(visible.minY, min(origin.y, visible.maxY - frame.height)),
                              width: frame.width, height: frame.height)
        }
        return restored
    }
}

/// Main-thread capture admission. Expiring a result does not release the
/// actual queued read; stop/start must not release it either.
struct ClipboardHistoryCaptureState {
    private(set) var generation = 0
    private(set) var inFlight = false
    private(set) var needsBaseline = true

    mutating func restart() {
        generation &+= 1
        needsBaseline = true
    }

    mutating func invalidate() {
        generation &+= 1
    }

    mutating func begin() -> Int? {
        guard !inFlight else { return nil }
        inFlight = true
        generation &+= 1
        return generation
    }

    func accepts(_ token: Int) -> Bool {
        token == generation
    }

    mutating func expire(_ token: Int) {
        if accepts(token) { invalidate() }
    }

    mutating func finish() {
        inFlight = false
    }

    mutating func didBaseline() {
        needsBaseline = false
    }
}

/// Dictation apps such as Superwhisper type by putting their text on the
/// clipboard, pasting it, and putting back whatever was there a moment later.
/// An explicit temporary-content mark lets history recognize that return
/// without treating ordinary repeated copies as a paste-and-restore.
enum ClipboardHistoryPasteRestore {
    /// How long after an explicitly temporary write the previous clipboard
    /// can come back without a second copy notice.
    static let window: TimeInterval = 3

    static func isWithinWindow(capturedAt: Date, now: Date) -> Bool {
        now >= capturedAt && now.timeIntervalSince(capturedAt) <= window
    }
}

/// Apps a history pick only copies into. Remote desktop clients rebuild the
/// remote keyboard from the physical keys, so a synthetic ⌘V or ⌃V arrives
/// without its modifier and types a bare "v" into the session (#3781). The
/// pick stays on the clipboard, which the client shares with the session, for
/// the user to paste themselves.
enum ClipboardHistoryPasteTarget {
    /// Windows App keeps the bundle identifier of Microsoft Remote Desktop.
    static let copyOnlyBundleIDs: Set<String> = [
        "com.microsoft.rdc.macos",
        "com.microsoft.rdc.mac",
    ]

    static func acceptsSyntheticPaste(bundleID: String?) -> Bool {
        bundleID.map { !copyOnlyBundleIDs.contains($0) } ?? true
    }
}

/// Decides whether a polled pasteboard change count is a new copy.
///
/// The count normally only grows, but it lives in the pasteboard server
/// (pboard): when that process crashes or is restarted, launchd starts a new
/// one whose count begins again near zero. A plain `read > last` check then
/// rejects every later copy until the new count climbs past the old one,
/// which can take days, so history silently stops recording.
enum ClipboardHistoryChangeCount {
    /// The count to adopt, or nil when the read carries nothing new.
    /// - Parameters:
    ///   - read: the count observed by this poll.
    ///   - since: the last known count when this poll was scheduled. Every
    ///     count known then came from the same server before the read was
    ///     queued, so only a server restart can make `read` lower than it.
    ///   - last: the last known count now, which a write finishing while the
    ///     read was in flight (history copy, paste as plain text, auto-clear)
    ///     may have raised past `read`. That stale read stays rejected.
    static func accepted(read: Int, since: Int, last: Int) -> Int? {
        if read < since { return read }
        return read > last ? read : nil
    }
}

enum ClipboardHistoryEntryKind: String, Codable {
    case text
    case image
    case files
}

struct ClipboardHistoryEntry: Codable, Equatable, Identifiable {
    let id: UUID
    /// The content for text entries; empty for images and files, whose display
    /// strings are derived so they never go stale in storage.
    var text: String
    var copiedAt: Date
    var pinnedAt: Date?
    let kind: ClipboardHistoryEntryKind
    /// Absolute paths for `.files` entries, in the order they were copied.
    let filePaths: [String]
    /// PNG file name inside the clipboard image store for `.image` entries.
    let imageFile: String?
    /// SHA-256 of the PNG data, so re-copying the same image refreshes the
    /// existing entry instead of storing a duplicate file.
    let imageHash: String?
    let imageWidth: Int?
    let imageHeight: Int?
    /// The app the copy came from, when the history could tell. Optional, so
    /// a history written before it existed still decodes, and an older
    /// version reading this file skips the key.
    var sourceBundleID: String?
    /// The group the entry was filed under. Only pinned entries belong to
    /// one, so the history's limits never take a filed copy away; unpinning
    /// takes it out again.
    var pinboardID: UUID?

    init(id: UUID = UUID(),
         text: String,
         copiedAt: Date = Date(),
         pinnedAt: Date? = nil,
         kind: ClipboardHistoryEntryKind = .text,
         filePaths: [String] = [],
         imageFile: String? = nil,
         imageHash: String? = nil,
         imageWidth: Int? = nil,
         imageHeight: Int? = nil) {
        self.id = id
        self.text = text
        self.copiedAt = copiedAt
        self.pinnedAt = pinnedAt
        self.kind = kind
        self.filePaths = filePaths
        self.imageFile = imageFile
        self.imageHash = imageHash
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
    }

    var isPinned: Bool {
        pinnedAt != nil
    }

    var fileNames: [String] {
        filePaths.map { ($0 as NSString).lastPathComponent }
    }

    var imageDimensionsLabel: String {
        guard let imageWidth, let imageHeight else { return "" }
        return "\(imageWidth)×\(imageHeight)"
    }

    var preview: String {
        switch kind {
        case .text:
            let prefix = text.prefix(ClipboardHistoryEditing.previewCharacters)
            let collapsed = prefix
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\t", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let visible = collapsed.isEmpty ? String(prefix) : collapsed
            return prefix.endIndex == text.endIndex ? visible : visible + "…"
        case .image:
            return imageDimensionsLabel
        case .files:
            return fileNames.joined(separator: ", ")
        }
    }

    /// `preview` with its line breaks kept, for a card tall enough to show
    /// the shape of a snippet or a list. Tabs still become spaces.
    var cardPreview: String {
        guard kind == .text else { return preview }
        let prefix = text.prefix(ClipboardHistoryEditing.previewCharacters)
        let spaced = prefix
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = spaced.isEmpty ? String(prefix) : spaced
        return prefix.endIndex == text.endIndex ? visible : visible + "…"
    }

    /// The color a text entry spells out, if that is all it holds.
    var color: ColorValue? {
        kind == .text ? ColorValue(text: text) : nil
    }

    /// The web address a text entry holds, if it holds nothing else, so a
    /// card can show it as a link. Only http and https with a host qualify.
    var linkURL: URL? {
        guard kind == .text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2048,
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else { return nil }
        return url
    }

    /// `preview` collapsed further to a menu bar sized excerpt, for the
    /// optional "show latest copy" status item. `preview` itself renders an
    /// image as bare dimensions (nothing else displays it raw — every other
    /// image row builds its own labeled string instead), so this adds the
    /// same localized "Image" label those rows show next to the dimensions.
    func menuBarText(maxCharacters: Int) -> String {
        let base: String
        if kind == .image {
            let imageLabel = FeatureStrings.clipboard(L10n.shared.language).imageEntryLabel
            base = "\(imageLabel) · \(imageDimensionsLabel)"
        } else {
            // The preview folds line feeds and tabs; a single-line menu bar
            // title also cannot carry a carriage return or a Unicode line break.
            base = preview.components(separatedBy: .newlines).joined(separator: " ")
        }
        guard base.count > maxCharacters else { return base }
        return String(base.prefix(maxCharacters)) + "…"
    }

    /// Same clipboard content, regardless of when it was copied: re-copying
    /// refreshes the existing entry instead of duplicating it.
    func matchesContent(of other: ClipboardHistoryEntry) -> Bool {
        guard kind == other.kind else { return false }
        switch kind {
        case .text: return text == other.text
        case .image: return imageHash != nil && imageHash == other.imageHash
        case .files: return filePaths == other.filePaths
        }
    }

    /// How much of an entry the search index folds. A saved document can run
    /// to `ClipboardHistoryEditing.maxCharacters`, and folding all of it for
    /// every rebuild of the history's search cache cost tens of megabytes and
    /// hundreds of milliseconds for a handful of long entries. The index
    /// covers the opening of each entry; the deferred pass in
    /// `ClipboardHistoryService` covers the rest of the text.
    static let indexCharacters = 4_096

    /// `text` cut to `limit` grapheme clusters, without splitting a Character,
    /// plus whether anything was cut.
    static func indexedText(_ text: String, limit: Int = indexCharacters) -> (text: String, isTruncated: Bool) {
        // Native strings count UTF-8 bytes without walking the text, and a
        // grapheme cluster is never fewer than one byte, so a text within the
        // byte limit is within the character limit too.
        guard text.utf8.count > limit else { return (text, false) }
        let end = text.index(text.startIndex, offsetBy: limit, limitedBy: text.endIndex) ?? text.endIndex
        return end == text.endIndex ? (text, false) : (String(text[..<end]), true)
    }

    /// Includes the localized image label and dimensions for image entries.
    func searchableText(imageLabel: String) -> String {
        switch kind {
        case .text: return text
        case .image: return "\(imageLabel) png \(imageDimensionsLabel)"
        case .files:
            let names = fileNames.joined(separator: " ")
            let hasImage = filePaths.contains { ClipboardHistoryImageSupport.isImageFileName($0) }
            return hasImage ? "\(imageLabel) \(names)" : names
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, copiedAt, pinnedAt, kind, filePaths, imageFile, imageHash, imageWidth, imageHeight
        case sourceBundleID
        case pinboardID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try container.decode(String.self, forKey: .text)
        copiedAt = try container.decodeIfPresent(Date.self, forKey: .copiedAt) ?? Date()
        pinnedAt = try container.decodeIfPresent(Date.self, forKey: .pinnedAt)
        // Histories written before images and files existed decode as text.
        kind = try container.decodeIfPresent(ClipboardHistoryEntryKind.self, forKey: .kind) ?? .text
        filePaths = try container.decodeIfPresent([String].self, forKey: .filePaths) ?? []
        imageFile = try container.decodeIfPresent(String.self, forKey: .imageFile)
        imageHash = try container.decodeIfPresent(String.self, forKey: .imageHash)
        imageWidth = try container.decodeIfPresent(Int.self, forKey: .imageWidth)
        imageHeight = try container.decodeIfPresent(Int.self, forKey: .imageHeight)
        sourceBundleID = try container.decodeIfPresent(String.self, forKey: .sourceBundleID)
        pinboardID = try container.decodeIfPresent(UUID.self, forKey: .pinboardID)
    }
}

enum ClipboardHistoryEditing {
    /// A copied document should stay available, while a pathological
    /// pasteboard payload still has a firm in-memory and on-disk bound.
    static let maxCharacters = 1_000_000
    static let maxStoredTextUTF8Bytes = 64 * 1_024 * 1_024
    static let maxEncodedHistoryBytes = 96 * 1_024 * 1_024
    /// Rows only need enough text to fill their three visible lines. Keeping
    /// this bounded prevents a very large saved document from being copied
    /// again merely to draw its list preview.
    static let previewCharacters = 2_000
    /// A hover tooltip is a transient popup, not a list row: previewCharacters
    /// would let a whole page of prose through and read as a wall of text.
    static let tooltipCharacters = 200

    struct EncodedHistory {
        let entries: [ClipboardHistoryEntry]
        let data: Data
    }

    static func storableText(_ text: String) -> String? {
        guard text.count <= maxCharacters,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return text
    }

    static func canSave(original: String, draft: String) -> Bool {
        guard let text = storableText(draft) else { return false }
        return text != original
    }

    /// The list with one entry moved in front of another, as a card dropped
    /// on another card of the shelf lands; nil when the move is not one the
    /// history allows (the same entry, a missing one, or a pinned entry
    /// crossing into the unpinned ones or back).
    static func movedEntries(_ entries: [ClipboardHistoryEntry], moving id: UUID,
                             before targetID: UUID) -> [ClipboardHistoryEntry]? {
        guard id != targetID,
              let from = entries.firstIndex(where: { $0.id == id }),
              let target = entries.firstIndex(where: { $0.id == targetID }),
              entries[from].isPinned == entries[target].isPinned else { return nil }
        var moved = entries
        let entry = moved.remove(at: from)
        let insertion = moved.firstIndex(where: { $0.id == targetID }) ?? target
        moved.insert(entry, at: insertion)
        return moved == entries ? nil : moved
    }

    /// A copy taken again is rebuilt from what was read, but the group the
    /// user filed it under is theirs and stays with it while it is pinned.
    static func keepingUserChoices(of existing: ClipboardHistoryEntry,
                                   in recopied: ClipboardHistoryEntry) -> ClipboardHistoryEntry {
        var entry = recopied
        entry.pinboardID = entry.isPinned ? existing.pinboardID : nil
        return entry
    }

    /// `retentionDays` drops recent entries copied longer ago than that, even
    /// under `recentLimit`; 0 keeps them. Pinned entries never expire, and
    /// `ageExemptIDs` (an entry open in the editor) wait until they are let go.
    /// An unpinned entry lands at the top of the recent list, so it counts as
    /// just used: keeping its original copy date would let the retention
    /// window drop it on the spot and silently undo the unpin.
    static func unpinned(_ entry: ClipboardHistoryEntry, now: Date = Date()) -> ClipboardHistoryEntry {
        var entry = entry
        entry.pinnedAt = nil
        entry.pinboardID = nil
        entry.copiedAt = now
        return entry
    }

    static func retainedEntries(_ entries: [ClipboardHistoryEntry],
                                recentLimit: Int,
                                retentionDays: Int = 0,
                                ageExemptIDs: Set<UUID> = [],
                                now: Date = Date(),
                                textByteLimit: Int = maxStoredTextUTF8Bytes) -> [ClipboardHistoryEntry] {
        var remainingBytes = max(0, textByteLimit)
        func retained(_ candidates: [ClipboardHistoryEntry], limit: Int?) -> [ClipboardHistoryEntry] {
            var result: [ClipboardHistoryEntry] = []
            for entry in candidates {
                if let limit, result.count >= limit { break }
                let byteCount = entry.kind == .text ? entry.text.utf8.count : 0
                guard byteCount <= remainingBytes else { continue }
                remainingBytes -= byteCount
                result.append(entry)
            }
            return result
        }
        let pinned = retained(entries.filter(\.isPinned), limit: nil)
        let recentLimitOrNil = recentLimit <= 0 ? nil : recentLimit
        let cutoff = retentionDays > 0
            ? now.addingTimeInterval(-Double(retentionDays) * 86_400)
            : nil
        let recent = retained(entries.filter { entry in
            guard !entry.isPinned else { return false }
            guard let cutoff, !ageExemptIDs.contains(entry.id) else { return true }
            return entry.copiedAt >= cutoff
        }, limit: recentLimitOrNil)
        return pinned + recent
    }

    static func preservesPinnedEntries(from original: [ClipboardHistoryEntry],
                                       in retained: [ClipboardHistoryEntry]) -> Bool {
        let retainedIDs = Set(retained.map(\.id))
        return original.lazy.filter(\.isPinned).allSatisfy { retainedIDs.contains($0.id) }
    }

    static func canLoadEncodedHistory(byteCount: Int?) -> Bool {
        guard let byteCount else { return false }
        return byteCount >= 0 && byteCount <= maxEncodedHistoryBytes
    }

    /// Whether the pinned entries alone still fit the saved file. The encoder
    /// below keeps pinned entries first and drops whatever no longer fits, so
    /// a pin or an edit that fails this check would lose a pinned entry.
    static func pinnedEntriesFit(_ entries: [ClipboardHistoryEntry],
                                 byteLimit: Int = maxEncodedHistoryBytes) -> Bool {
        let pinned = entries.filter(\.isPinned)
        // JSON escaping turns one UTF-8 byte into at most six, and an entry's
        // other fields stay well under 512 bytes, so a small pinned set is
        // never encoded on the main thread just to be measured.
        let rawBound = pinned.reduce(0) { total, entry in
            total + 512 + entry.text.utf8.count + (entry.imageFile?.utf8.count ?? 0)
                + entry.filePaths.reduce(0) { $0 + $1.utf8.count + 3 }
        }
        guard rawBound > (byteLimit - 2) / 6 else { return true }
        let encoder = JSONEncoder()
        var encodedSize = 2 // Opening and closing brackets.
        for (offset, entry) in pinned.enumerated() {
            guard let encoded = try? encoder.encode(entry) else { return false }
            encodedSize += encoded.count + (offset == 0 ? 0 : 1)
            if encodedSize > byteLimit { return false }
        }
        return true
    }

    /// Encodes a readable snapshot without ever writing a file the next
    /// launch would reject. JSON escaping can make stored data much larger
    /// than the raw UTF-8 text budget, so the encoded bound must be enforced
    /// on the actual bytes rather than estimated from the strings.
    static func encodedHistory(_ entries: [ClipboardHistoryEntry],
                               byteLimit: Int = maxEncodedHistoryBytes) -> EncodedHistory? {
        guard byteLimit >= 2 else { return nil }
        let encoder = JSONEncoder()
        let ordered = entries.filter(\.isPinned) + entries.filter { !$0.isPinned }
        var retained: [ClipboardHistoryEntry] = []
        var encodedEntries: [Data] = []
        var encodedSize = 2 // Opening and closing brackets.

        for entry in ordered {
            guard let encoded = try? encoder.encode(entry) else { return nil }
            let addedSize = encoded.count + (encodedEntries.isEmpty ? 0 : 1)
            guard encodedSize + addedSize <= byteLimit else { continue }
            retained.append(entry)
            encodedEntries.append(encoded)
            encodedSize += addedSize
        }

        var data = Data(capacity: encodedSize)
        data.append(0x5B)
        for (index, encoded) in encodedEntries.enumerated() {
            if index > 0 { data.append(0x2C) }
            data.append(encoded)
        }
        data.append(0x5D)
        return EncodedHistory(entries: retained, data: data)
    }
}

/// Lays copied JSON out for reading in the preview. Only the whitespace
/// between tokens changes: re-encoding through JSONSerialization would also
/// reorder keys and respell numbers, and the preview has to show what the
/// paste will give.
enum ClipboardJSONFormat {
    static let maxBytes = 256 * 1_024
    /// Deep nesting indents every line again, so a small input can lay out
    /// to many times its size; past this the preview keeps the copied text.
    static let maxOutputBytes = 4 * maxBytes

    static func pretty(_ text: String) -> String? {
        guard text.utf8.count <= maxBytes,
              let first = text.first(where: { !$0.isWhitespace }), first == "{" || first == "[",
              (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil
        else { return nil }
        let scalars = Array(text.unicodeScalars)
        let blanks: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r"]
        var out = String.UnicodeScalarView()
        // Never less than the layout's size: the input plus what it adds.
        var size = text.utf8.count
        var depth = 0, index = 0, inString = false, escaped = false
        func newline() {
            out.append("\n")
            out.append(contentsOf: String(repeating: " ", count: depth * 2).unicodeScalars)
            size += 1 + depth * 2
        }
        while index < scalars.count {
            guard size <= maxOutputBytes else { return nil }
            let scalar = scalars[index]
            index += 1
            if inString {
                out.append(scalar)
                if escaped {
                    escaped = false
                } else if scalar == "\\" {
                    escaped = true
                } else if scalar == "\"" {
                    inString = false
                }
                continue
            }
            switch scalar {
            case _ where blanks.contains(scalar):
                continue
            case "\"":
                inString = true
                out.append(scalar)
            case "{", "[":
                out.append(scalar)
                // An empty object or array stays on one line.
                var next = index
                while next < scalars.count, blanks.contains(scalars[next]) { next += 1 }
                if next < scalars.count, scalars[next] == (scalar == "{" ? "}" : "]") {
                    out.append(scalars[next])
                    index = next + 1
                } else {
                    depth += 1
                    newline()
                }
            case "}", "]":
                // JSONSerialization takes a trailing comma, whose line break
                // would leave an empty line before the bracket.
                while out.last == " " { out.removeLast() }
                if out.last == "\n" { out.removeLast() }
                depth -= 1
                newline()
                out.append(scalar)
            case ",":
                out.append(scalar)
                newline()
            case ":":
                out.append(contentsOf: ": ".unicodeScalars)
                size += 1
            default:
                out.append(scalar)
            }
        }
        return String(out)
    }
}

/// How large a picture from the history or a screen capture is read for
/// text recognition. Screen OCR hands Vision its whole capture, so a 5K or
/// 6K screenshot keeps every pixel and its small text; only a larger
/// picture, like a long scrolling capture, is scaled down to this area to
/// bound its bitmap.
enum ClipboardImageRecognition {
    static let maxPixels = 24_000_000

    /// The longest side to decode a `width` by `height` picture at.
    static func decodeMaxPixelSize(width: Int, height: Int) -> Int {
        let longest = max(width, height, 1)
        let pixels = Double(max(width, 1)) * Double(max(height, 1))
        guard pixels > Double(maxPixels) else { return longest }
        return max(1, Int(Double(longest) * (Double(maxPixels) / pixels).squareRoot()))
    }

    /// The same bound for a picture already in memory, like a capture in a
    /// screenshot preview: the size to scale it to, or nil to read it whole.
    static func scaledSize(width: Int, height: Int) -> (width: Int, height: Int)? {
        let longest = max(width, height, 1)
        let side = decodeMaxPixelSize(width: width, height: height)
        guard side < longest else { return nil }
        let shorter = max(1, Int(Double(min(width, height)) * Double(side) / Double(longest)))
        return width >= height ? (width: side, height: shorter) : (width: shorter, height: side)
    }
}

struct ClipboardHistorySearchFolded: Equatable {
    /// Shares the source string with the entry so an unchanged entry can reuse its fold without copying a prefix.
    let source: String
    let normalizedText: String
    /// The words of `normalizedText`, or nil when the index is only the
    /// opening of a longer text. A truncated word set would rank a match that
    /// happens to fall on a word boundary deep inside a document as a whole
    /// word hit over the same match in a short entry.
    let words: Set<String>?
    /// Whether the index covers the whole entry.
    let isComplete: Bool

    init(source: String, limit: Int = ClipboardHistoryEntry.indexCharacters) {
        self.source = source
        let indexed = ClipboardHistoryEntry.indexedText(source, limit: limit)
        isComplete = !indexed.isTruncated
        let folded = ClipboardHistorySearch.normalized(indexed.text)
        self.normalizedText = folded
        self.words = isComplete ? ClipboardHistorySearch.words(in: folded) : nil
    }
}

struct ClipboardHistorySearchCandidate: Equatable {
    var index: Int
    var isPinned: Bool
    /// True when the entry runs past `ClipboardHistoryEntry.indexCharacters`,
    /// so `normalizedText` covers only its opening and a match further in
    /// needs the service's deferred full-text pass.
    let isIndexTruncated: Bool
    private(set) var normalizedText: String
    private(set) var words: Set<String>?

    init(index: Int,
         isPinned: Bool,
         normalizedText: String,
         words: Set<String>?,
         isIndexTruncated: Bool) {
        self.index = index
        self.isPinned = isPinned
        self.normalizedText = normalizedText
        self.words = words
        self.isIndexTruncated = isIndexTruncated
    }

    /// A candidate folded from scratch in one call, for tests and one-off
    /// comparisons against the cached index.
    init(index: Int,
         text: String,
         isPinned: Bool,
         limit: Int = ClipboardHistoryEntry.indexCharacters) {
        let folded = ClipboardHistorySearchFolded(source: text, limit: limit)
        self.init(index: index,
                  isPinned: isPinned,
                  normalizedText: folded.normalizedText,
                  words: folded.words,
                  isIndexTruncated: !folded.isComplete)
    }
}

struct ClipboardHistorySearchCache {
    private var foldedEntries: [UUID: ClipboardHistorySearchFolded] = [:]
    private var cachedCandidates: [ClipboardHistorySearchCandidate] = []
    private var cachedStamp: Int?
    private var cachedImageLabel: String?

    var cachedEntryCount: Int { foldedEntries.count }
    var candidateCount: Int { cachedCandidates.count }
    private(set) var foldCount = 0

    mutating func candidates(for entries: [ClipboardHistoryEntry],
                             stamp: Int,
                             imageLabel: String) -> [ClipboardHistorySearchCandidate] {
        if cachedStamp == stamp && cachedImageLabel == imageLabel {
            return cachedCandidates
        }

        if entries.isEmpty {
            clear()
            cachedStamp = stamp
            cachedImageLabel = imageLabel
            return []
        }

        var nextFolded: [UUID: ClipboardHistorySearchFolded] = [:]
        nextFolded.reserveCapacity(entries.count)

        let candidates = entries.enumerated().map { index, entry in
            let source = entry.searchableText(imageLabel: imageLabel)
            let folded: ClipboardHistorySearchFolded
            if let existing = foldedEntries[entry.id], existing.source == source {
                folded = existing
            } else {
                folded = ClipboardHistorySearchFolded(source: source)
                foldCount += 1
            }
            nextFolded[entry.id] = folded
            return ClipboardHistorySearchCandidate(index: index,
                                                   isPinned: entry.isPinned,
                                                   normalizedText: folded.normalizedText,
                                                   words: folded.words,
                                                   isIndexTruncated: !folded.isComplete)
        }

        foldedEntries = nextFolded
        cachedStamp = stamp
        cachedImageLabel = imageLabel
        cachedCandidates = candidates
        return candidates
    }

    mutating func prune(keeping entries: [ClipboardHistoryEntry], imageLabel: String? = nil) {
        if entries.isEmpty {
            clear()
            return
        }
        guard !foldedEntries.isEmpty || !cachedCandidates.isEmpty else { return }
        guard let label = imageLabel ?? cachedImageLabel else { return }
        cachedCandidates.removeAll()
        cachedStamp = nil
        var retained: [UUID: ClipboardHistorySearchFolded] = [:]
        retained.reserveCapacity(foldedEntries.count)
        for entry in entries {
            if let existing = foldedEntries[entry.id],
               existing.source == entry.searchableText(imageLabel: label) {
                retained[entry.id] = existing
            }
        }
        foldedEntries = retained
    }

    func isCached(id: UUID) -> Bool {
        foldedEntries[id] != nil
    }

    mutating func clear() {
        foldedEntries.removeAll()
        cachedCandidates.removeAll()
        cachedStamp = nil
        cachedImageLabel = nil
    }
}

enum ClipboardHistorySearchSurface: Hashable { case quick, view(UUID), commandBar }
typealias ClipboardHistorySearchResults = (query: String, stamp: Int, imageLabel: String, result: [ClipboardHistoryEntry])

enum ClipboardHistorySearch {
    static func rankedIndexes(candidates: [ClipboardHistorySearchCandidate],
                              matching query: String,
                              completeText: ((Int) -> String)? = nil,
                              isCancelled: () -> Bool = { false }) -> [Int] {
        let normalizedQuery = normalized(query)
        let tokens = queryTokens(normalizedQuery)
        guard !tokens.isEmpty else { return candidates.map(\.index) }

        var matches: [(index: Int, score: Int)] = []
        for candidate in candidates {
            if isCancelled() { return [] }
            // Hold at most one document's full fold and word set during the background pass.
            let full = candidate.isIndexTruncated ? completeText.map { normalized($0(candidate.index)) } : nil
            let text = full ?? candidate.normalizedText
            guard tokens.allSatisfy({ text.contains($0) }) else { continue }
            if isCancelled() { return [] }
            let score = score(for: text, words: full.map { words(in: $0) } ?? candidate.words,
                              normalizedQuery: normalizedQuery, tokens: tokens, isPinned: candidate.isPinned)
            matches.append((candidate.index, score))
        }
        return matches.sorted {
            $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score
        }.map(\.index)
    }

    static func matches(_ text: String, query: String) -> Bool {
        let normalizedQuery = normalized(query)
        let tokens = queryTokens(normalizedQuery)
        guard !tokens.isEmpty else { return true }
        let normalizedText = normalized(text)
        return tokens.allSatisfy { normalizedText.contains($0) }
    }

    /// Non-empty search tokens from a raw query, split by whitespace.
    static func searchTokens(for query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    /// Finds all matching character ranges in `text` for the given tokens,
    /// matching case-insensitively, diacritic-insensitively, and width-insensitively.
    static func highlightRanges(in text: String, tokens: [String]) -> [Range<String.Index>] {
        guard !text.isEmpty, !tokens.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = []
        for token in tokens {
            guard !token.isEmpty else { continue }
            var search = text.startIndex..<text.endIndex
            while search.lowerBound < text.endIndex,
                  let r = text.range(of: token,
                                     options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                     range: search) {
                ranges.append(r)
                if r.upperBound == search.lowerBound {
                    break
                }
                search = r.upperBound..<text.endIndex
            }
        }
        return ranges
    }

    static func words(in normalizedText: String) -> Set<String> {
        Set(normalizedText.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private static func score(for text: String,
                              words: Set<String>?,
                              normalizedQuery: String,
                              tokens: [String],
                              isPinned: Bool) -> Int {
        var score = isPinned ? 30 : 0
        if words != nil && text == normalizedQuery { score += 1_200 }
        if text.hasPrefix(normalizedQuery) { score += 900 }
        if text.contains(normalizedQuery) { score += 700 }

        for token in tokens {
            // Only the opening of a long entry is indexed, so word boundaries
            // seen there say nothing about the match itself: every token
            // inside such an entry scores the same flat match.
            guard let words else {
                score += 40
                continue
            }
            if words.contains(token) {
                score += 140
            } else if words.contains(where: { $0.hasPrefix(token) }) {
                score += 80
            } else {
                score += 40
            }
        }
        return score
    }

    private static func queryTokens(_ normalizedQuery: String) -> [String] {
        normalizedQuery
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    static func normalized(_ value: String) -> String {
        value
            // No locale: Turkish folds a dotted I to a dotless one, and a
            // search that inherited the Mac's locale would stop finding
            // "ISTANBUL" for someone who typed "istanbul".
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: nil)
            .lowercased()
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Marks what a clipboard search matched in a row's text. Only the matches
/// change: the rest keeps the font and color modifiers of the `Text` it goes
/// into, so a row looks the same with and without a search.
enum SearchHighlightText {
    /// More than any history row shows within its line limit, even in a wide
    /// history window. A long preview is searched and styled only this far,
    /// so typing in a large history of long texts stays cheap.
    static let visibleCharacters = 500

    /// The part of `string` a highlighted row draws, with an ellipsis when
    /// it is cut.
    static func excerpt(_ string: String) -> String {
        guard let end = string.index(string.startIndex, offsetBy: visibleCharacters, limitedBy: string.endIndex),
              end < string.endIndex else { return string }
        return String(string[..<end]) + "…"
    }

    /// A nil `highlightColor` keeps the text's own color, so the matches
    /// stand out by weight alone.
    static func highlighted(_ string: String,
                            tokens: [String],
                            fontSize: CGFloat,
                            highlightColor: Color? = .accentColor,
                            highlightWeight: Font.Weight = .semibold) -> AttributedString {
        let visible = excerpt(string)
        var attributed = AttributedString(visible)
        for range in ClipboardHistorySearch.highlightRanges(in: visible, tokens: tokens) {
            guard let attributedRange = Range(range, in: attributed) else { continue }
            if let highlightColor { attributed[attributedRange].foregroundColor = highlightColor }
            attributed[attributedRange].font = .system(size: fontSize, weight: highlightWeight)
        }
        return attributed
    }

    /// A row's text: the plain string while nothing is searched.
    static func text(_ string: String,
                     tokens: [String],
                     fontSize: CGFloat,
                     highlightColor: Color? = .accentColor) -> Text {
        guard !tokens.isEmpty else { return Text(string) }
        return Text(highlighted(string, tokens: tokens, fontSize: fontSize, highlightColor: highlightColor))
    }
}

enum ClipboardHistorySelection {
    static func previewEntry(preferredID: UUID?,
                             visibleEntries: [ClipboardHistoryEntry],
                             selectedEntry: ClipboardHistoryEntry?) -> ClipboardHistoryEntry? {
        if let preferredID,
           let entry = visibleEntries.first(where: { $0.id == preferredID }) {
            return entry
        }
        return selectedEntry
    }
}

enum ClipboardHistoryPreview {
    static func handlesSpace(selectionIsVisible: Bool, hasModifiers: Bool) -> Bool {
        selectionIsVisible && !hasModifiers
    }
}

enum ClipboardHistoryNavigation {
    /// How far a key moves the highlight, or nil when it is not a move.
    /// Down and Control-N go forward and up and Control-P back in both
    /// layouts. The cards run left to right, so a plain side arrow walks
    /// them too; with a modifier, or in the list, it stays with the search
    /// field's caret.
    static func step(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, key: String?,
                     layout: ClipboardHistoryLayout) -> Int? {
        let sideArrowsMove = modifiers.isEmpty && layout.sideArrowsMoveSelection
        if keyCode == UInt16(kVK_DownArrow) || (modifiers == [.control] && key == "n")
            || (sideArrowsMove && keyCode == UInt16(kVK_RightArrow)) {
            return 1
        }
        if keyCode == UInt16(kVK_UpArrow) || (modifiers == [.control] && key == "p")
            || (sideArrowsMove && keyCode == UInt16(kVK_LeftArrow)) {
            return -1
        }
        return nil
    }

    /// Which way a key turns the shelf's group tabs, or nil. Control-Tab and
    /// Control-Shift-Tab do, as they switch tabs elsewhere on the Mac, and
    /// Command with a side arrow while the search is empty, where it would
    /// otherwise move a caret that has nowhere to go. Plain Tab and
    /// Shift-Tab stay with the window's focus traversal, and with no groups
    /// there is nothing to turn, so no key is taken at all.
    static func pinboardStep(keyCode: UInt16, modifiers: NSEvent.ModifierFlags,
                             layout: ClipboardHistoryLayout, queryIsEmpty: Bool, hasPinboards: Bool) -> Int? {
        guard layout == .cards, hasPinboards else { return nil }
        if keyCode == UInt16(kVK_Tab) {
            if modifiers == [.control] { return 1 }
            if modifiers == [.control, .shift] { return -1 }
            return nil
        }
        guard queryIsEmpty, modifiers == [.command] else { return nil }
        if keyCode == UInt16(kVK_RightArrow) { return 1 }
        if keyCode == UInt16(kVK_LeftArrow) { return -1 }
        return nil
    }
}

enum ClipboardHistoryEscape {
    enum Action: Equatable {
        case clearBatchSelection
        case hideWindow
    }

    /// Esc backs out one layer at a time - selection, then the window.
    /// Preview is a persistent view setting, not a layer: only clicking its
    /// own toggle turns it off (or Space, but only once arrow-key navigation
    /// has made a row's selection visible - see `ClipboardHistoryPreview
    /// .handlesSpace`; while the search field has focus, Space just types),
    /// so a keystroke meant to close the panel can never silently re-hide
    /// it first.
    static func action(batchCount: Int) -> Action {
        batchCount > 0 ? .clearBatchSelection : .hideWindow
    }
}

enum ClipboardHistoryFocus {
    /// Which side owns an ordinary key press while a text view holds focus in
    /// the quick panel. A composing input method always wins: Return confirms
    /// the candidate, the arrows walk it and Esc drops it, so claiming those
    /// keys leaves the search field unusable in Chinese, Japanese and Korean.
    /// Outside composition the multiline editor keeps its editing keys, while
    /// the search field (a field editor) and the read-only preview leave the
    /// list's shortcuts intact.
    static func textViewOwnsKeys(isComposing: Bool, isFieldEditor: Bool, isEditable: Bool) -> Bool {
        isComposing || (isEditable && !isFieldEditor)
    }
}

enum ClipboardHistoryBatch {
    static func combinedText(_ texts: [String]) -> String {
        texts.joined(separator: "\n")
    }

    static func orderedSelectedIndexes<ID: Hashable>(allIDs: [ID], selectedIDs: Set<ID>) -> [Int] {
        allIDs.indices.filter { selectedIDs.contains(allIDs[$0]) }
    }

    /// The ids a shift-click covers, Finder style: from the anchor row (the
    /// last one the user touched) to the clicked one, inclusive, in either
    /// direction.
    static func rangeSelectionIDs<ID>(allIDs: [ID], anchor: Int, target: Int) -> [ID] {
        guard !allIDs.isEmpty else { return [] }
        let low = min(max(min(anchor, target), 0), allIDs.count - 1)
        let high = min(max(max(anchor, target), 0), allIDs.count - 1)
        return Array(allIDs[low...high])
    }

    /// How a multi-item selection travels on the pasteboard. A selection made
    /// only of file items pastes as the files themselves, so Finder receives
    /// real files. A selection with any image in it pastes as rich text with
    /// the images embedded (Notes, Mail and TextEdit take both together),
    /// with the text parts doubling as the plain-text fallback. Anything else
    /// combines as text, file items contributing their paths.
    enum PasteMode: Equatable {
        case files([String])
        case text(String)
        case rich([RichPart])
    }

    enum RichPart: Equatable {
        case text(String)
        /// The image store file name for an `.image` entry.
        case image(String)
    }

    static func pasteMode(for entries: [ClipboardHistoryEntry]) -> PasteMode? {
        guard !entries.isEmpty else { return nil }
        if entries.allSatisfy({ $0.kind == .files }) {
            return .files(entries.flatMap(\.filePaths))
        }
        if entries.contains(where: { $0.kind == .image }) {
            let parts = entries.compactMap { entry -> RichPart? in
                switch entry.kind {
                case .text: return .text(entry.text)
                case .files: return .text(entry.filePaths.joined(separator: "\n"))
                case .image: return entry.imageFile.map(RichPart.image)
                }
            }
            return parts.isEmpty ? nil : .rich(parts)
        }
        let texts = entries.map { entry in
            entry.kind == .files ? entry.filePaths.joined(separator: "\n") : entry.text
        }
        return .text(combinedText(texts))
    }

    /// Whether a window-level ⌘C/⌘A belongs to the entry list instead of the
    /// search field. Only an explicit multi-selection claims the shortcut:
    /// arrow-key highlight alone must not steal copy or select-all from text
    /// editing in the field (⇧Enter still copies the highlighted row).
    /// ⌘A additionally falls to the list while the query is empty, where the
    /// field has nothing to select.
    static func listOwnsCopyShortcut(batchCount: Int) -> Bool {
        batchCount > 0
    }

    static func listOwnsSelectAllShortcut(batchCount: Int, queryIsEmpty: Bool) -> Bool {
        batchCount > 0 || queryIsEmpty
    }

    static func listOwnsDeleteShortcut(batchCount: Int) -> Bool {
        batchCount > 0
    }

    /// The plain-text side of a rich batch, for targets that only take text.
    static func richPlainText(_ parts: [RichPart]) -> String {
        combinedText(parts.compactMap { part in
            if case let .text(text) = part { return text }
            return nil
        })
    }
}

enum ClipboardHistoryCapturePolicy {
    static func isCopiedScreenshot(_ paths: [String], in directory: URL?) -> Bool {
        guard paths.count == 1,
              let directory else { return false }
        return ScreenshotSupport.isCopiedScreenshot(URL(fileURLWithPath: paths[0]), in: directory)
    }
}

enum ClipboardHistoryPasteboardText {
    /// RTFD and HTML can describe a copied image too. Look for cells on a
    /// single item before preferring its text over the bitmap. Refs #3818.
    static func cellText(from pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> String? {
        let tabular = types.first { $0 == .tabularText || $0.rawValue == "public.tab-separated-values-text" }
        let hasPreview = types.contains(.tiff) || types.contains(.png)
        guard tabular != nil || (hasPreview && types.contains(.html) && types.contains(.string)),
              let items = pasteboard.pasteboardItems, items.count == 1, let item = items.first
        else { return nil }
        if tabular == nil {
            guard let html = item.string(forType: .html), containsHTMLCells(html) else { return nil }
        }
        func nonblankText(_ type: NSPasteboard.PasteboardType) -> String? {
            guard let text = item.string(forType: type),
                  text.rangeOfCharacter(from: .whitespacesAndNewlines.inverted) != nil else { return nil }
            return text
        }
        return tabular.flatMap(nonblankText) ?? nonblankText(.string)
    }

    static func containsHTMLCells(_ html: String) -> Bool {
        // Inspect the markup without rendering HTML or loading its resources.
        // An image can itself be wrapped in a layout table.
        let options: String.CompareOptions = [.regularExpression, .caseInsensitive]
        guard let table = html.range(of: #"<table(?=[\s>])"#, options: options),
              let row = html.range(of: #"<tr(?=[\s>])"#, options: options, range: table.upperBound..<html.endIndex),
              html.range(of: #"<t[dh](?=[\s>])"#, options: options, range: row.upperBound..<html.endIndex) != nil
        else { return false }
        return html.range(of: #"<(?:img|picture|svg)(?=[\s/>])"#, options: options) == nil
    }

    static func preferredText(webURLString: String?, plainText: String?) -> String? {
        let plain = trimmed(plainText)
        if let plain,
           let normalizedPlain = normalizedWebURL(plain) {
            return normalizedPlain
        }

        guard let webURL = normalizedWebURL(webURLString) else { return plain }
        guard let plain else { return webURL }
        return shouldPreferWebURL(webURL, over: plain) ? webURL : plain
    }

    private static func shouldPreferWebURL(_ webURL: String, over plain: String) -> Bool {
        guard !plain.contains(where: \.isWhitespace) else { return false }
        if plain.hasPrefix("//") { return true }
        let stripped = stripWebScheme(webURL)
        return plain == stripped.withSlashes || plain == stripped.withoutSlashes
    }

    private static func normalizedWebURL(_ raw: String?) -> String? {
        guard let text = trimmed(raw),
              // A copy of several links keeps them apart with a line break, a
              // spreadsheet cell tab, or a space before the next word, and
              // `url` escapes all three the same way, taking the whole copy as
              // one link; `trimmed` has already dropped the outer ones.
              !text.contains(where: \.isWhitespace),
              let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url.absoluteString
    }

    private static func stripWebScheme(_ value: String) -> (withSlashes: String, withoutSlashes: String) {
        let lower = value.lowercased()
        let withSlashes: String
        if lower.hasPrefix("http://") {
            withSlashes = "//" + String(value.dropFirst("http://".count))
        } else if lower.hasPrefix("https://") {
            withSlashes = "//" + String(value.dropFirst("https://".count))
        } else {
            withSlashes = value
        }
        return (withSlashes, String(withSlashes.drop { $0 == "/" }))
    }

    private static func trimmed(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

extension NSPasteboard.PasteboardType {
    /// The nspasteboard.org mark naming the app that wrote the pasteboard,
    /// read beside the concealed mark below.
    static let source = NSPasteboard.PasteboardType("org.nspasteboard.source")
    /// Added by the system to a copy that arrived from another device over
    /// Universal Clipboard, which no app on this Mac made.
    static let remoteClipboard = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")
}

extension NSPasteboard {
    /// Signs a write Vorssaint makes for itself (copied OCR text, a Command
    /// Bar answer, a color), so the clipboard history does not credit it to
    /// whichever app happens to be in front. Called once the pasteboard is
    /// cleared, before or after the content: either way the mark joins the
    /// single item instead of adding one.
    func declareVorssaintSource() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        setString(bundleID, forType: .source)
    }
}

enum ClipboardHistorySensitiveText {
    /// The mark an app puts on the pasteboard to say the content is a secret
    /// and must not be recorded anywhere. It is a shared convention rather
    /// than a system feature, and the apps that keep passwords write it when
    /// they hand one over, so honoring it is the only way to leave a password
    /// out that does not depend on guessing what the text looks like.
    static let concealedPasteboardType = "org.nspasteboard.ConcealedType"

    /// Whether the pasteboard is carrying that mark. `NSPasteboard.types`
    /// already gathers the types of every item on it, so one read covers a
    /// mark written on its own item as well as one written next to the text.
    static func isConcealed(_ types: [String]) -> Bool {
        types.contains(concealedPasteboardType)
    }

    /// The marks an app puts on content it is about to take back, or that it
    /// made up rather than the person copying it: a dictation app pasting
    /// what it heard, for one. Neither is a copy worth keeping.
    static let transientPasteboardTypes: Set<String> = [
        "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
    ]

    static func isTransient(_ types: [String]) -> Bool {
        types.contains(where: transientPasteboardTypes.contains)
    }

    // A mention of "token" in a command, error or source code is not a
    // credential. Require a named field with a nonempty value, including
    // environment variables, quoted JSON keys, Authorization headers and
    // explicit command-line options such as --password VALUE.
    // Horizontal whitespace keeps an empty assignment from consuming the
    // next line of terminal output. Compile once for repeated clipboard reads.
    private static let credentialName = #"(?:password|passwd|secret|token|api[_-]?key|private[_-]?key|authorization)"#
    // Key names often go on past the credential word, as in SECRET_KEY,
    // aws_secret_access_key, secretKey, SECRET_KEY_BASE, password_confirmation
    // or PASSWORD_2. Only these endings count, so max_tokens or token_count
    // stay ordinary text.
    private static let credentialEnding = #"(?:[_-]?(?:access[_-]?)?key(?:[_-]?base)?|[_-]?confirmation|[_-]?\d{1,3})?"#
    private static let credentialAssignment = try? NSRegularExpression(
        pattern: #"(?<![\w-])(?:[\w-]*\#(credentialName)\#(credentialEnding)["']?[ \t]*[:=][ \t]*|--[\w-]*\#(credentialName)\#(credentialEnding)[ \t]+)["']?[^\s"'`,;{}\[\]]"#,
        options: [.caseInsensitive]
    )

    static func looksSensitive(_ text: String) -> Bool {
        if credentialAssignment?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            return true
        }
        if isWebURL(text) { return false }
        // An identifier code is nobody's secret, and it fits the shape below
        // exactly: long, unbroken, letters and digits with dashes between
        // them. Copying one around is ordinary work, so it stays (issue #423).
        if isIdentifierCode(text) { return false }

        guard text.count >= 20, text.count <= 160, !text.contains(where: { $0.isWhitespace }) else {
            return false
        }
        let hasLetter = text.contains { $0.isLetter }
        let hasDigit = text.contains { $0.isNumber }
        let hasSymbol = text.contains { !$0.isLetter && !$0.isNumber && !$0.isWhitespace }
        return hasLetter && hasDigit && hasSymbol
    }

    /// The one shape every system uses for a generated identifier: thirty-two
    /// hex digits in five dashed groups, optionally wrapped in braces. Kept
    /// strict on purpose, so nothing that merely resembles one gets a pass.
    private static func isIdentifierCode(_ text: String) -> Bool {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("{"), value.hasSuffix("}") {
            value = String(value.dropFirst().dropLast())
        }
        let groups = value.split(separator: "-", omittingEmptySubsequences: false)
        guard groups.map(\.count) == [8, 4, 4, 4, 12] else { return false }
        return groups.allSatisfy { $0.allSatisfy(\.isHexDigit) }
    }

    private static func isWebURL(_ text: String) -> Bool {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              url.host != nil else {
            return false
        }
        return true
    }
}

enum ClipboardHistoryImageSupport {
    /// The stored picture of an image entry: a single file name inside the
    /// image store, never a path that leads out of it. The image editor and
    /// a dragged card both find the picture through here.
    static func storedImageURL(for entry: ClipboardHistoryEntry, directory: URL) -> URL? {
        guard entry.kind == .image, let name = entry.imageFile,
              !name.isEmpty, (name as NSString).lastPathComponent == name
        else { return nil }
        return directory.appendingPathComponent(name)
    }

    static func editorImage(for entry: ClipboardHistoryEntry, directory: URL) -> NSImage? {
        storedImageURL(for: entry, directory: directory).flatMap { NSImage(contentsOf: $0) }
    }

    static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "webp", "bmp", "ico", "icns", "svg", "avif"
    ]

    static func isImageFileName(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    static func isImageFilePath(_ path: String, fileManager: FileManager = .default) -> Bool {
        guard isImageFileName(path) else { return false }
        return fileManager.fileExists(atPath: path)
    }
}

/// The color a card's header takes from the app a copy came from: the
/// average of the icon's saturated, visible pixels, kept dark enough that
/// white text stays readable on it. Pure math over RGBA bytes, so the view
/// only has to draw the icon small.
enum ClipboardCardTint {
    struct RGB: Equatable {
        let red: Double
        let green: Double
        let blue: Double
    }

    /// `pixels` holds premultiplied RGBA bytes. Nil when the icon has no
    /// color to speak of (a monochrome glyph), so the caller falls back.
    static func headerColor(rgba pixels: [UInt8]) -> RGB? {
        var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0
        var index = 0
        while index + 3 < pixels.count {
            let alpha = Double(pixels[index + 3]) / 255
            if alpha > 0.8 {
                let r = Double(pixels[index]) / 255 / alpha
                let g = Double(pixels[index + 1]) / 255 / alpha
                let b = Double(pixels[index + 2]) / 255 / alpha
                let maximum = max(r, g, b), minimum = min(r, g, b)
                let saturation = maximum > 0 ? (maximum - minimum) / maximum : 0
                // Near-white, near-black and gray pixels say nothing about
                // the app's color; vivid ones say the most.
                if saturation > 0.3, maximum > 0.25 {
                    red += r * saturation
                    green += g * saturation
                    blue += b * saturation
                    weight += saturation
                }
            }
            index += 4
        }
        // A few stray colored pixels on a gray icon are not its color.
        guard weight > Double(pixels.count / 4) * 0.04 else { return nil }
        return readable(RGB(red: red / weight, green: green / weight, blue: blue / weight))
    }

    /// Keeps white header text legible: a light color is darkened until its
    /// luminance sits below the threshold, its hue unchanged.
    static func readable(_ color: RGB, maximumLuminance: Double = 0.62) -> RGB {
        func luminance(_ c: RGB) -> Double { 0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue }
        let current = luminance(color)
        guard current > maximumLuminance, current > 0 else { return color }
        let factor = maximumLuminance / current
        return RGB(red: color.red * factor, green: color.green * factor, blue: color.blue * factor)
    }
}

/// A named, colored group of pinned entries. The list lives in
/// preferences as JSON, so it travels with a settings backup; which
/// entries belong to a group stays with the history itself.
struct ClipboardPinboard: Codable, Equatable, Identifiable {
    enum Tint: String, Codable, CaseIterable {
        case red, orange, yellow, green, teal, blue, purple, pink, gray

        var rgb: (red: Double, green: Double, blue: Double) {
            switch self {
            case .red: return (1.00, 0.27, 0.23)
            case .orange: return (1.00, 0.58, 0.00)
            case .yellow: return (1.00, 0.80, 0.00)
            case .green: return (0.20, 0.78, 0.35)
            case .teal: return (0.19, 0.69, 0.78)
            case .blue: return (0.04, 0.52, 1.00)
            case .purple: return (0.69, 0.32, 0.87)
            case .pink: return (1.00, 0.18, 0.33)
            case .gray: return (0.56, 0.56, 0.58)
            }
        }
    }

    static let limit = 24
    static let nameLimit = 40

    let id: UUID
    var name: String
    var tint: Tint

    init(id: UUID = UUID(), name: String, tint: Tint) {
        self.id = id
        self.name = name
        self.tint = tint
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, tint
    }

    /// A color this version does not know reads as blue rather than
    /// dropping the whole group.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        tint = (try? container.decode(Tint.self, forKey: .tint)) ?? .blue
    }

    /// Trimmed and capped, or nil when nothing is left to name the group.
    static func sanitizedName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(nameLimit))
    }

    /// Decodes the stored list, dropping repeats, nameless groups and any
    /// past the limit, so a damaged or tampered value cannot wedge the bar.
    static func decodedList(_ raw: String?) -> [ClipboardPinboard] {
        guard let raw, !raw.isEmpty, let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([ClipboardPinboard].self, from: data)
        else { return [] }
        var seen = Set<UUID>()
        return decoded.compactMap { board -> ClipboardPinboard? in
            guard seen.insert(board.id).inserted, let name = sanitizedName(board.name) else { return nil }
            var board = board
            board.name = name
            return board
        }
        .prefix(limit)
        .map { $0 }
    }

    static func encodedList(_ boards: [ClipboardPinboard]) -> String {
        guard let data = try? JSONEncoder().encode(Array(boards.prefix(limit))) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// The next color in turn, so new groups tell apart at a glance.
    static func nextTint(after boards: [ClipboardPinboard]) -> Tint {
        let all = Tint.allCases.filter { $0 != .gray }
        return all[boards.count % all.count]
    }
}

/// What a card carries when dragged out of the history: its content, for
/// Finder and other apps, and its id for the shelf's own group tabs.
enum ClipboardEntryDrag {
    /// The mark a dragged card carries, visible to this app only, so the
    /// shelf's group tabs know which entry arrived.
    static let entryType = UTType(exportedAs: "com.vorssaint.clipboard-entry", conformingTo: .data)

    /// A picture goes as a temporary copy written only when a drop asks for
    /// it: a drop on the same volume would otherwise move the history's own
    /// file away.
    static func provider(for entry: ClipboardHistoryEntry, imageDirectory: URL?) -> NSItemProvider {
        let provider = NSItemProvider()
        switch entry.kind {
        case .text:
            if let url = entry.linkURL {
                provider.registerObject(url as NSURL, visibility: .all)
            }
            provider.registerObject(entry.text as NSString, visibility: .all)
        case .image:
            // A stale or damaged entry offers no picture, so other apps
            // decline the drop; the shelf's own group tabs still take it.
            if let source = storedImage(for: entry, imageDirectory: imageDirectory) {
                let fileName = ScreenshotSupport.fileName(
                    prefix: FeatureStrings.clipboard(L10n.shared.language).imageEntryLabel,
                    date: entry.copiedAt)
                provider.suggestedName = (fileName as NSString).deletingPathExtension
                provider.registerFileRepresentation(forTypeIdentifier: UTType.png.identifier,
                                                    fileOptions: [], visibility: .all) { completion in
                    do {
                        // Checked again at the drop, which comes later: the
                        // history may have let the picture go meanwhile.
                        guard let data = storedPNGData(at: source) else {
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        let copy = try ScreenshotSupport.temporaryDragFile(data: data, name: fileName)
                        // The receiver reads the file after the gesture ends.
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60 * 60) {
                            try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
                        }
                        completion(copy, false, nil)
                    } catch {
                        completion(nil, false, error)
                    }
                    return nil
                }
            }
        case .files:
            if let path = entry.filePaths.first(where: { FileManager.default.fileExists(atPath: $0) }) {
                provider.registerObject(URL(fileURLWithPath: path) as NSURL, visibility: .all)
            }
        }
        provider.registerDataRepresentation(forTypeIdentifier: entryType.identifier,
                                            visibility: .ownProcess) { completion in
            completion(Data(entry.id.uuidString.utf8), nil)
            return nil
        }
        return provider
    }

    /// The picture a dragged image card hands out: the entry's stored file,
    /// found the way the image editor finds it, while it is still a regular
    /// file there. Nil for any other entry, or a stale or invalid one.
    static func storedImage(for entry: ClipboardHistoryEntry, imageDirectory: URL?) -> URL? {
        guard let imageDirectory,
              let url = ClipboardHistoryImageSupport.storedImageURL(for: entry, directory: imageDirectory),
              (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
        else { return nil }
        return url
    }

    /// The stored file's bytes, only while they still are a PNG picture,
    /// which is what the drag promised.
    static func storedPNGData(at url: URL) -> Data? {
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let data = try? Data(contentsOf: url),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              CGImageSourceGetType(source) as String? == UTType.png.identifier
        else { return nil }
        return data
    }

    /// One dragging item per file of a card holding several, which a single
    /// item provider cannot carry. The first also carries the card's id, so
    /// the shelf's group tabs take it too. Empty for any other card.
    static func fileDraggingItems(for entry: ClipboardHistoryEntry, at point: CGPoint) -> [NSDraggingItem] {
        guard entry.kind == .files else { return [] }
        let urls = entry.filePaths.filter { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
        guard urls.count > 1 else { return [] }
        return urls.enumerated().map { index, url in
            let writer: NSPasteboardWriting
            if index == 0 {
                let item = NSPasteboardItem()
                item.setString(url.absoluteString, forType: .fileURL)
                item.setData(Data(entry.id.uuidString.utf8),
                             forType: NSPasteboard.PasteboardType(entryType.identifier))
                writer = item
            } else {
                writer = url as NSURL
            }
            let dragging = NSDraggingItem(pasteboardWriter: writer)
            let offset = CGFloat(min(index, 4)) * 6
            dragging.setDraggingFrame(NSRect(x: point.x - 24 + offset, y: point.y - 24 - offset,
                                             width: 48, height: 48),
                                      contents: NSWorkspace.shared.icon(forFile: url.path))
            return dragging
        }
    }

    /// Reads the entry a drop carries, then calls back on the main thread.
    /// False, and no callback, for anything that did not start as a card.
    static func loadEntryID(from providers: [NSItemProvider],
                            completion: @escaping (UUID) -> Void) -> Bool {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(entryType.identifier)
        }) else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: entryType.identifier) { data, _ in
            guard let data, let text = String(data: data, encoding: .utf8),
                  let id = UUID(uuidString: text) else { return }
            DispatchQueue.main.async { completion(id) }
        }
        return true
    }
}

/// Hands files out as copies, never moves: they belong to wherever the user
/// copied them from.
final class ClipboardFileDragSource: NSObject, NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
