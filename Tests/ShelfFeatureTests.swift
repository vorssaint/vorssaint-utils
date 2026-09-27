// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import VMStatisticsCompat

enum ShelfFeatureTests {
    static func run(_ suite: TestSuite) {
        func expectEqual(_ actual: String, _ expected: String, _ label: String,
                         file: StaticString = #filePath, line: UInt = #line) {
            suite.expect(actual == expected, "\(label): got \(actual), expected \(expected)",
                         file: file, line: line)
        }
        // MARK: Shelf shortcut Finder selection

        do {
            let file = URL(fileURLWithPath: "/tmp/a.txt")
            let other = URL(fileURLWithPath: "/tmp/b.txt")

            var requests = ShelfShortcutSelectionRequests()
            let ticket = requests.begin()
            suite.expect(requests.resolve(ticket, urls: [file], stillAllowed: true) == .add([file]),
                   "a reply for the current shortcut press adds its Finder selection")
            suite.expect(requests.resolve(ticket, urls: [file], stillAllowed: true) == .discard,
                   "a reply is settled only once")

            requests = ShelfShortcutSelectionRequests()
            let empty = requests.begin()
            suite.expect(requests.resolve(empty, urls: [], stillAllowed: true) == .toggle,
                   "an empty Finder selection keeps the ordinary shortcut toggle")

            requests = ShelfShortcutSelectionRequests()
            let first = requests.begin()
            let second = requests.begin()
            suite.expect(requests.resolve(first, urls: [file], stillAllowed: true) == .discard,
                   "a delayed reply from an earlier press is dropped once the shortcut was pressed again")
            suite.expect(requests.resolve(second, urls: [other], stillAllowed: true) == .add([other]),
                   "the latest press still receives its reply after an older one arrived late")

            requests = ShelfShortcutSelectionRequests()
            let beforeReset = requests.begin()
            requests.invalidate()
            suite.expect(!requests.hasPending
                    && requests.resolve(beforeReset, urls: [file], stillAllowed: true) == .discard,
                   "clearing or turning off the Shelf drops a reply that arrives afterwards")
            suite.expect(requests.resolve(beforeReset, urls: [], stillAllowed: true) == .discard,
                   "a dropped request cannot toggle the Shelf later either")

            requests = ShelfShortcutSelectionRequests()
            let disabled = requests.begin()
            suite.expect(requests.resolve(disabled, urls: [file], stillAllowed: false) == .discard,
                   "a reply is rechecked against the feature state when it arrives")
            suite.expect(!requests.hasPending, "a rejected reply does not stay pending")

            requests = ShelfShortcutSelectionRequests()
            let again = requests.begin()
            suite.expect(requests.resolve(again, urls: [file], stillAllowed: true,
                                          shelvedPaths: [file.standardizedFileURL.path]) == .toggle,
                   "pressing the shortcut again on files already shelved toggles the shelf instead of adding them twice")
            let mixed = requests.begin()
            suite.expect(requests.resolve(mixed, urls: [file, other], stillAllowed: true,
                                          shelvedPaths: [file.standardizedFileURL.path]) == .add([other]),
                   "only the selected files the shelf does not hold yet are added")
        }

        // MARK: Shelf persistence

        suite.expect(ShelfSelectionSupport.rangeSelectionIDs(
            allIDs: ["a", "b", "c", "d"], anchorID: "b", targetID: "d") == ["b", "c", "d"],
               "shelf shift-click selects the forward visible range")
        suite.expect(ShelfSelectionSupport.rangeSelectionIDs(
            allIDs: ["a", "b", "c", "d"], anchorID: "d", targetID: "b") == ["b", "c", "d"],
               "shelf shift-click selects the reverse visible range")
        suite.expect(ShelfSelectionSupport.rangeSelectionIDs(
            allIDs: ["a", "b"], anchorID: nil, targetID: "b") == ["b"],
               "shelf shift-click without an anchor starts at the clicked tile")
        suite.expect(ShelfSelectionSupport.rangeSelectionIDs(
            allIDs: ["a", "b"], anchorID: "a", targetID: "missing").isEmpty,
               "shelf shift-click ignores a tile outside the visible list")
        suite.expect(ShelfSelectionSupport.isClearSelectionShortcut(
            keyCode: 53, hasSelectionModifiers: false),
               "shelf Escape clears the current selection")
        suite.expect(!ShelfSelectionSupport.isClearSelectionShortcut(
            keyCode: 53, hasSelectionModifiers: true),
               "shelf keeps modified Escape available for other shortcuts")
        suite.expect(!ShelfSelectionSupport.isClearSelectionShortcut(
            keyCode: 36, hasSelectionModifiers: false),
               "shelf does not clear selection for an unrelated key")

        suite.expect(ShelfInteractionSupport.allowsAutomaticOpen(
            sourceBundleIdentifier: "com.example.Editor",
            excludedBundleIdentifiers: ["com.example.Browser"]),
               "shelf automatic opening allows apps outside the exclusion list")
        suite.expect(!ShelfInteractionSupport.allowsAutomaticOpen(
            sourceBundleIdentifier: "com.example.Browser",
            excludedBundleIdentifiers: ["com.example.Browser"]),
               "shelf automatic opening stays off for an excluded source app")
        suite.expect(ShelfInteractionSupport.allowsAutomaticOpen(
            sourceBundleIdentifier: nil,
            excludedBundleIdentifiers: ["com.example.Browser"]),
               "shelf automatic opening does not false-block an unknown drag source")

        var gesture = ShelfDragGesture.tracking
        suite.expect(!gesture.shouldOpenWithShift(shiftDown: false) { true },
               "shelf Shift trigger ignores a drag without Shift")
        suite.expect(gesture.shouldOpenWithShift(shiftDown: true) { true },
               "shelf Shift trigger opens when Shift goes down during a content drag")
        suite.expect(!gesture.shouldOpenWithShift(shiftDown: true) { true },
               "shelf Shift trigger opens once per press, so closing it while holding Shift keeps it closed")
        suite.expect(!gesture.shouldOpenWithShift(shiftDown: false) { true }
                && gesture.shouldOpenWithShift(shiftDown: true) { true },
               "shelf Shift trigger opens again after Shift is released and pressed")
        // The watchdog closed the previous gesture without a mouse-up.
        // The next mouse-dragged event begins a gesture without a mouse-down.
        gesture = .idle
        suite.expect(!gesture.shouldOpenWithShift(shiftDown: true) { true },
               "a closed shelf gesture ignores Shift until another drag starts")
        gesture = .tracking
        suite.expect(gesture.shouldOpenWithShift(shiftDown: true) { true }
                && !gesture.shouldOpenWithShift(shiftDown: true) { true },
               "a drag after a watchdog close opens once with Shift already held")
        gesture = .tracking
        suite.expect(!gesture.shouldOpenWithShift(shiftDown: true) { false }
                && gesture.shouldOpenWithShift(shiftDown: true) { true },
               "shelf Shift trigger waits for content while Shift is held, so a window move never opens it")
        gesture = .tracking
        var checkedContent = false
        _ = gesture.shouldOpenWithShift(shiftDown: false) { checkedContent = true; return true }
        suite.expect(!checkedContent,
               "shelf Shift trigger skips the pasteboard check while Shift is up")
        suite.expect(ShelfInteractionSupport.shouldCloseAfterDrag(
            dropAccepted: true, draggedItemCount: 2, closeAfterDrop: true, pinned: false),
               "shelf closes after a real accepted external drag")
        suite.expect(!ShelfInteractionSupport.shouldCloseAfterDrag(
            dropAccepted: false, draggedItemCount: 2, closeAfterDrop: true, pinned: false),
               "shelf stays open after a cancelled drag")
        suite.expect(!ShelfInteractionSupport.shouldCloseAfterDrag(
            dropAccepted: true, draggedItemCount: 0, closeAfterDrop: true, pinned: false),
               "shelf internal merges do not dismiss the panel")
        suite.expect(!ShelfInteractionSupport.shouldCloseAfterDrag(
            dropAccepted: true, draggedItemCount: 2, closeAfterDrop: true, pinned: true),
               "shelf pin overrides close after drop")
        suite.expect(ShelfInteractionSupport.shouldRemoveAfterDrag(
            dropAccepted: true, draggedItemCount: 1, removeAfterDrop: true),
               "shelf removes an accepted item when automatic removal is on")
        suite.expect(!ShelfInteractionSupport.shouldRemoveAfterDrag(
            dropAccepted: true, draggedItemCount: 1, removeAfterDrop: false),
               "shelf retains an accepted item when automatic removal is off")
        let pinnedDragID = UUID(), looseDragID = UUID()
        suite.expect(ShelfInteractionSupport.removableAfterDrag([pinnedDragID, looseDragID],
                                                                protectedIDs: [pinnedDragID]) == [looseDragID],
               "a pinned shelf item stays after a drag-out while the rest of the drag leaves")
        suite.expect(ShelfInteractionSupport.offersMoveOutside(removeAfterDrop: true, dragIncludesPinned: false,
                                                               dragIncludesPackageContent: false)
                && !ShelfInteractionSupport.offersMoveOutside(removeAfterDrop: true, dragIncludesPinned: true,
                                                              dragIncludesPackageContent: false)
                && !ShelfInteractionSupport.offersMoveOutside(removeAfterDrop: false, dragIncludesPinned: false,
                                                              dragIncludesPackageContent: false),
               "a drag holding a pinned shelf item only offers a copy outside the app")
        suite.expect(!ShelfInteractionSupport.offersMoveOutside(removeAfterDrop: true, dragIncludesPinned: false,
                                                                dragIncludesPackageContent: true),
               "a drag holding package content only offers a copy outside the app")
        let packages: (URL) -> Bool = { ["photoslibrary", "app"].contains($0.pathExtension) }
        suite.expect(ShelfInteractionSupport.isInsidePackage(URL(fileURLWithPath:
            "/Users/me/Pictures/Photos Library.photoslibrary/resources/derivatives/E/photo.jpeg"),
                                                             isPackage: packages)
                && ShelfInteractionSupport.isInsidePackage(URL(fileURLWithPath:
            "/Applications/Tool.app/Contents/Resources/icon.png"), isPackage: packages),
               "a file stored deep inside a package is package content")
        suite.expect(!ShelfInteractionSupport.isInsidePackage(URL(fileURLWithPath:
            "/Users/me/Desktop/Exports/photo.jpeg"), isPackage: packages)
                && !ShelfInteractionSupport.isInsidePackage(URL(fileURLWithPath:
            "/Users/me/Pictures/Photos Library.photoslibrary"), isPackage: packages)
                && !ShelfInteractionSupport.isInsidePackage(URL(fileURLWithPath:
            "/Applications/Tool.app"), isPackage: packages),
               "ordinary files and whole packages may still be moved")

        suite.expect(!ShelfInteractionSupport.isContentDrag(
            gestureChangeCount: 5, restingChangeCount: 5, changeCount: 5, beganInDock: false,
            hasDroppableContent: { true }),
               "moving a window past retained pasteboard content is not a content drag")
        suite.expect(!ShelfInteractionSupport.isContentDrag(
            gestureChangeCount: 5, restingChangeCount: 5, changeCount: 6, beganInDock: false,
            hasDroppableContent: { false }),
               "a pasteboard bump without droppable content is not a content drag")
        suite.expect(ShelfInteractionSupport.isContentDrag(
            gestureChangeCount: 5, restingChangeCount: 5, changeCount: 6, beganInDock: false,
            hasDroppableContent: { true }),
               "content published during the gesture is a content drag")
        suite.expect(ShelfInteractionSupport.isContentDrag(
            gestureChangeCount: 6, restingChangeCount: 5, changeCount: 6, beganInDock: true,
            hasDroppableContent: { true }),
               "a Dock stack drag published before the mouse-down was seen is a content drag")
        suite.expect(!ShelfInteractionSupport.isContentDrag(
            gestureChangeCount: 5, restingChangeCount: 5, changeCount: 5, beganInDock: true,
            hasDroppableContent: { true }),
               "holding or dragging a Dock icon over retained content is not a content drag (#2212)")
        suite.expect(!ShelfInteractionSupport.isContentDrag(
            gestureChangeCount: 6, restingChangeCount: 5, changeCount: 6, beganInDock: false,
            hasDroppableContent: { true }),
               "outside the Dock, content published before the gesture began is not a content drag")
        for beganInDock in [false, true] {
            suite.expect(!ShelfInteractionSupport.isContentDrag(
                gestureChangeCount: 5, restingChangeCount: 5, changeCount: 5, beganInDock: beganInDock,
                hasDroppableContent: { fatalError("droppable check must stay lazy") }),
                   "an unchanged pasteboard skips the content inspection (Dock: \(beganInDock))")
        }

        // MARK: Shelf pasteboard / file promises (#1554)
        // Promises must activate the shelf before a concrete file exists.

        suite.expect(ShelfPasteboardSupport.isFilePromiseType(
            "Apple files promise pasteboard type"),
               "legacy Apple files promise type is a file promise")
        suite.expect(ShelfPasteboardSupport.isFilePromiseType(
            "com.apple.pasteboard.promised-file-content-type"),
               "modern promised-file-content-type is a file promise")
        suite.expect(ShelfPasteboardSupport.isFilePromiseType(
            "com.apple.pasteboard.promised-file-url"),
               "promised-file-url is a file promise")
        for type in NSFilePromiseReceiver.readableDraggedTypes {
            suite.expect(ShelfPasteboardSupport.isFilePromiseType(type),
                   "NSFilePromiseReceiver type \(type) is recognized as a file promise")
        }
        // Pasteboard: text (0), promise with two files (1), link (2), and a
        // receiver with no promised item behind it.
        let mixedDropOrder = ShelfPasteboardSupport.mergedItemIndices(
            companionPositions: [0, 2], receiverIndices: [0, 0, 1], promisePositions: [1])
        suite.expect(mixedDropOrder == [0, 2, 3, 1, 4],
               "a mixed drop keeps promised files where they were dropped (got \(mixedDropOrder))")
        // Chromium writes a promised image but never completes the promise,
        // so its inline bytes stand in for the promise when they match it.
        let chromiumImageTypes = ["org.chromium.chromium-initiated-drag",
                                  "org.chromium.chromium-renderer-initiated-drag", "public.url",
                                  "org.webmproject.webp", "public.jpeg",
                                  "com.apple.pasteboard.promised-file-url",
                                  "com.apple.pasteboard.promised-file-content-type"]
        suite.expect(ShelfPasteboardSupport.chromiumInlineImageType(
            itemTypes: chromiumImageTypes, promisedTypes: ["org.webmproject.webp"]) == "org.webmproject.webp",
               "a Chromium image drag keeps the inline bytes of its promised WebP")
        suite.expect(ShelfPasteboardSupport.chromiumInlineImageType(
            itemTypes: chromiumImageTypes, promisedTypes: ["public.jpeg"]) == "public.jpeg",
               "a Chromium image drag keeps the inline bytes of its promised JPEG")
        suite.expect(ShelfPasteboardSupport.chromiumInlineImageType(
            itemTypes: chromiumImageTypes.filter { !$0.hasPrefix("org.chromium.") },
            promisedTypes: ["public.jpeg"]) == nil,
               "a promise from another app is still received, even with matching inline data")
        suite.expect(ShelfPasteboardSupport.chromiumInlineImageType(
            itemTypes: chromiumImageTypes, promisedTypes: ["public.png"]) == nil,
               "inline data of another type never replaces the promised file")
        suite.expect(ShelfPasteboardSupport.chromiumInlineImageType(
            itemTypes: chromiumImageTypes, promisedTypes: ["public.jpeg", "public.jpeg"]) == nil,
               "an item promising more than one file is still received")
        suite.expect(ShelfPasteboardSupport.chromiumInlineImageType(
            itemTypes: chromiumImageTypes + ["com.adobe.pdf"], promisedTypes: ["com.adobe.pdf"]) == nil,
               "only promised images use the inline bytes")
        let inlineNames: [(String?, String, String)] = [
            ("https://example.com/wiki/SMRR_60.webp", "org.webmproject.webp", "SMRR_60.webp"),
            ("https://example.com/a/photo.jpg?w=200#top", "public.jpeg", "photo.jpg"),
            ("https://example.com/a/my%20pic.png", "public.png", "my pic.png"),
            ("https://example.com/image", "public.jpeg", "image.jpeg"),
            ("https://example.com/show.php", "org.webmproject.webp", "show.php.webp"),
            ("https://example.com/Yonah_II_display_2.jpg", "org.webmproject.webp", "Yonah_II_display_2.webp"),
            ("https://example.com/photo.JPG", "public.jpeg", "photo.JPG"),
            ("https://example.com/", "public.png", "Image.png"),
            ("https://example.com/.hidden.jpg", "public.jpeg", "Image.jpeg"),
            ("data:image/png;base64,AAAA", "public.png", "Image.png"),
            ("https://example.com/a%2Fb.png", "public.png", "Image.png"),
            ("https://example.com/a%00b.png", "public.png", "Image.png"),
            ("https://example.com/a%3Ab.png", "public.png", "Image.png"),
            ("https://example.com/a%5Cb.png", "public.png", "Image.png"),
            ("https://example.com/a%252Fb.png", "public.png", "Image.png"),
            ("https://example.com/a%E2%80%AEgnp.app", "public.png", "Image.png"),
            ("https://example.com/a.png/", "public.png", "Image.png"),
            ("file:///tmp/image.jpg", "public.jpeg", "Image.jpeg"),
            ("https://example.com/" + String(repeating: "x", count: 240) + ".png", "public.png", "Image.png"),
            (nil, "org.webmproject.webp", "Image.webp")
        ]
        for (source, type, expected) in inlineNames {
            let name = ShelfPasteboardSupport.inlineImageFileName(
                sourceURL: source.flatMap(URL.init(string:)), type: type, fallbackBase: "Image")
            suite.expect(name == expected,
                   "an inline image from \(source ?? "no URL") is named \(expected) (got \(name ?? "nil"))")
        }
        suite.expect(!ShelfPasteboardSupport.isFilePromiseType("public.file-url"),
               "ordinary file URLs are not classified as file promises")
        suite.expect(ShelfPasteboardSupport.isDroppablePasteboardType(
            "Apple files promise pasteboard type"),
               "file promises count as droppable shelf content")
        suite.expect(ShelfPasteboardSupport.isDroppablePasteboardType("public.file-url"),
               "file URLs still count as droppable shelf content")
        suite.expect(ShelfPasteboardSupport.isDroppablePasteboardType(
            NSPasteboard.PasteboardType.string.rawValue),
               "plain text still counts as droppable shelf content")
        suite.expect(!ShelfPasteboardSupport.isDroppablePasteboardType(
            "com.vorssaint.tests.not-a-real-pasteboard-type"),
               "unrelated pasteboard types do not activate the shelf")
        ShelfContextMenuRequestTests.run(suite)
        ShelfFileResolutionTests.run(suite)
        ShelfFilePromiseTests.run(suite)
        ShelfDropRoutingTests.run(suite)

        // MARK: Shelf and the screenshot editor (#2812)

        do {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("vorss-generated-tests-\(UUID())")
            defer { try? fm.removeItem(at: root) }
            let store = root.appendingPathComponent("store")
            let data = Data("edited capture".utf8)
            let name = "Screenshot 2026-10-07 at 21.47.24.png"
            let first = ShelfPersistenceSupport.writeGeneratedFile(data, named: name, in: store, container: root)
            let second = ShelfPersistenceSupport.writeGeneratedFile(data, named: name, in: store, container: root)
            suite.expect(first?.lastPathComponent == name && second?.lastPathComponent == name
                    && first != second && first.flatMap { try? Data(contentsOf: $0) } == data,
                   "a generated file keeps its name, and another with the same name gets its own folder")
            if let first {
                let folder = first.deletingLastPathComponent()
                let fileMode = (try? fm.attributesOfItem(atPath: first.path))?[.posixPermissions] as? Int
                let folderMode = (try? fm.attributesOfItem(atPath: folder.path))?[.posixPermissions] as? Int
                suite.expect(folder.deletingLastPathComponent().standardizedFileURL.path == store.standardizedFileURL.path
                        && UUID(uuidString: folder.lastPathComponent) != nil
                        && fileMode == 0o600 && folderMode == 0o700,
                       "a generated file is owner-only, in a private folder right inside the store")
                suite.expect(ShelfPersistenceSupport.containsKeptFile(under: folder.path, keptPaths: [first.path]),
                       "the startup sweep keeps a generated file's folder while its item is on the shelf")
                ShelfFilePromiseTransfer.discard([first], in: store)
                suite.expect(!fm.fileExists(atPath: folder.path),
                       "discarding a generated file takes its folder with it")
            }
            for unsafe in ["", ".", "..", "../outside.png", "nested/name.png"] {
                suite.expect(ShelfPersistenceSupport.writeGeneratedFile(data, named: unsafe, in: store,
                                                                        container: root) == nil,
                       "a generated file named \(unsafe.debugDescription) is refused")
            }
            let unwritableName = String(repeating: "x", count: 300) + ".png"
            suite.expect(ShelfPersistenceSupport.writeGeneratedFile(data, named: unwritableName, in: store,
                                                                    container: root) == nil,
                   "a file-system write failure refuses the generated file")
            let storeEntries = (try? fm.contentsOfDirectory(atPath: store.path)) ?? []
            suite.expect(storeEntries.count == 1,
                   "refused names and failed writes leave no folder behind, found \(storeEntries.count) entries")
        }
        let shotURL = URL(fileURLWithPath: "/tmp/shot.png")
        suite.expect(ShelfInteractionSupport.editableImage(in: [shotURL]) == shotURL
                && ShelfInteractionSupport.editableImage(in: [URL(fileURLWithPath: "/tmp/PHOTO.JPG")]) != nil,
               "a single image on the shelf can open in the screenshot editor")
        suite.expect(ShelfInteractionSupport.editableImage(in: [shotURL, URL(fileURLWithPath: "/tmp/b.png")]) == nil
                && ShelfInteractionSupport.editableImage(in: []) == nil
                && ShelfInteractionSupport.editableImage(in: [URL(fileURLWithPath: "/tmp/notes.txt")]) == nil
                && ShelfInteractionSupport.editableImage(in: [URL(fileURLWithPath: "/tmp/clip.mov")]) == nil,
               "the editor is offered for exactly one image, never for several items or other files")

        // MARK: Shelf reveal

        let revealChildA = UUID()
        let revealChildB = UUID()
        let revealNested = UUID()
        let revealPile = UUID()
        let revealDeepPile = UUID()
        let revealLoose = UUID()
        let revealTree = [
            ShelfRevealNode(id: revealLoose),
            ShelfRevealNode(id: revealPile, children: [
                ShelfRevealNode(id: revealChildA),
                ShelfRevealNode(id: revealDeepPile, children: [
                    ShelfRevealNode(id: revealNested),
                ]),
            ]),
            ShelfRevealNode(id: revealChildB),
        ]

        suite.expect(ShelfRevealSupport.visibleAncestorID(of: revealLoose,
                                                    in: revealTree,
                                                    expanded: []) == revealLoose,
               "a top level item reveals itself")
        suite.expect(ShelfRevealSupport.visibleAncestorID(of: revealChildA,
                                                    in: revealTree,
                                                    expanded: []) == revealPile,
               "a child of a collapsed pile reveals the pile, since the child has no tile")
        suite.expect(ShelfRevealSupport.visibleAncestorID(of: revealChildA,
                                                    in: revealTree,
                                                    expanded: [revealPile]) == revealChildA,
               "a child of an expanded pile reveals the child itself")
        suite.expect(ShelfRevealSupport.visibleAncestorID(of: revealNested,
                                                    in: revealTree,
                                                    expanded: []) == revealPile,
               "an item two levels down reveals the outermost collapsed ancestor")
        suite.expect(ShelfRevealSupport.visibleAncestorID(of: revealNested,
                                                    in: revealTree,
                                                    expanded: [revealPile]) == revealDeepPile,
               "expanding only the outer pile reveals the inner pile, not the item inside it")
        suite.expect(ShelfRevealSupport.visibleAncestorID(of: revealNested,
                                                    in: revealTree,
                                                    expanded: [revealPile, revealDeepPile]) == revealNested,
               "expanding every ancestor reveals the item itself")
        suite.expect(ShelfRevealSupport.visibleAncestorID(of: UUID(),
                                                    in: revealTree,
                                                    expanded: []) == nil,
               "an id that is not on the shelf reveals nothing")

        suite.expect(ShelfRevealSupport.shouldReveal(serial: 1, lastHonored: nil),
               "the shelf's first ever add is always revealed")
        suite.expect(!ShelfRevealSupport.shouldReveal(serial: 1, lastHonored: 1),
               "an already honored serial does not reveal again, e.g. a pile expanding with nothing added")
        suite.expect(ShelfRevealSupport.shouldReveal(serial: 2, lastHonored: 1),
               "a new serial reveals even when the resolved target repeats, e.g. two drops into the same collapsed pile")

        suite.expect(ShelfTileLayout.columnCount(contentWidth: 276,
                                           tileWidth: 78,
                                           spacing: 10,
                                           inset: 4) == 3,
               "the shelf's own width fits three tile columns")
        suite.expect(ShelfTileLayout.columnCount(contentWidth: 40,
                                           tileWidth: 78,
                                           spacing: 10,
                                           inset: 4) == 1,
               "a width too small for one tile still reports a single column")

        let revealTile = CGSize(width: 78, height: 88)
        suite.expect(ShelfTileLayout.tileFrame(index: 0,
                                         columns: 3,
                                         tileSize: revealTile,
                                         spacing: 10,
                                         inset: 4) == CGRect(x: 4, y: 4, width: 78, height: 88),
               "the first tile sits at the inset")
        suite.expect(ShelfTileLayout.tileFrame(index: 2,
                                         columns: 3,
                                         tileSize: revealTile,
                                         spacing: 10,
                                         inset: 4) == CGRect(x: 180, y: 4, width: 78, height: 88),
               "the last tile of the first row advances by the column stride")
        suite.expect(ShelfTileLayout.tileFrame(index: 3,
                                         columns: 3,
                                         tileSize: revealTile,
                                         spacing: 10,
                                         inset: 4) == CGRect(x: 4, y: 102, width: 78, height: 88),
               "the fourth tile wraps to the second row")
        suite.expect(ShelfTileLayout.tileFrame(index: 6,
                                         columns: 3,
                                         tileSize: revealTile,
                                         spacing: 10,
                                         inset: 4) == CGRect(x: 4, y: 200, width: 78, height: 88),
               "the seventh tile lands on the third row, the case this change exists for")
        suite.expect(ShelfTileLayout.tileFrame(index: 2,
                                         columns: 1,
                                         tileSize: revealTile,
                                         spacing: 10,
                                         inset: 4) == CGRect(x: 4, y: 200, width: 78, height: 88),
               "a single column puts every tile in its own row")

        // Absolute frames in an AppKit document view mirror for nobody. The
        // mirrored grid is measured in from the trailing edge of the content,
        // so the width a short row cannot fill stays on the side the reader
        // ends on — reversing the column index would leave it on the right.
        let mirrorTile = CGSize(width: 78, height: 88)
        suite.expect(ShelfTileLayout.tileFrame(index: 0, columns: 3, tileSize: mirrorTile,
                                               spacing: 10, inset: 4, mirroredIn: 276)
                == CGRect(x: 194, y: 4, width: 78, height: 88),
                     "the first mirrored tile sits one inset in from the trailing edge")
        suite.expect(ShelfTileLayout.tileFrame(index: 3, columns: 3, tileSize: mirrorTile,
                                               spacing: 10, inset: 4, mirroredIn: 276)
                == CGRect(x: 194, y: 102, width: 78, height: 88),
                     "a mirrored row starts again at the trailing edge")
        suite.expect(ShelfTileLayout.tileFrame(index: 2, columns: 3, tileSize: mirrorTile,
                                               spacing: 10, inset: 4, mirroredIn: 276).minX == 18
                && ShelfTileLayout.tileFrame(index: 2, columns: 3, tileSize: mirrorTile,
                                             spacing: 10, inset: 4).minX == 180,
                     "the leftover width of a mirrored grid falls on the leading side")
        // A sideways strip wider than its viewport has to open at the end its
        // flow starts from, but only when that end actually moved. A rebuild a
        // tile started after a merge carries no memory of an earlier one, and
        // must leave the scroll where the reader had it rather than yanking the
        // strip to either end.
        suite.expect(ShelfScrollStart.shouldRealign(rightToLeft: true, lastRightToLeft: nil,
                                                   contentSize: CGSize(width: 300, height: 100),
                                                   lastContentSize: nil) == false
                && ShelfScrollStart.shouldRealign(rightToLeft: false, lastRightToLeft: nil,
                                                  contentSize: CGSize(width: 300, height: 100),
                                                  lastContentSize: nil) == false,
                     "a rebuild with no memory of an earlier one leaves the scroll alone")
        suite.expect(ShelfScrollStart.shouldRealign(rightToLeft: true, lastRightToLeft: false,
                                                   contentSize: CGSize(width: 300, height: 100),
                                                   lastContentSize: CGSize(width: 300, height: 100))
                && ShelfScrollStart.shouldRealign(rightToLeft: false, lastRightToLeft: true,
                                                  contentSize: CGSize(width: 300, height: 100),
                                                  lastContentSize: CGSize(width: 300, height: 100)),
                     "a direction flip sends the strip to the end it now starts from")
        suite.expect(ShelfScrollStart.shouldRealign(rightToLeft: true, lastRightToLeft: true,
                                                   contentSize: CGSize(width: 400, height: 100),
                                                   lastContentSize: CGSize(width: 300, height: 100))
                && ShelfScrollStart.shouldRealign(rightToLeft: false, lastRightToLeft: false,
                                                  contentSize: CGSize(width: 400, height: 100),
                                                  lastContentSize: CGSize(width: 300, height: 100)) == false,
                     "a resize moves the end only for a mirrored strip")
        suite.expect(ShelfScrollStart.shouldRealign(rightToLeft: true, lastRightToLeft: true,
                                                   contentSize: CGSize(width: 300, height: 100),
                                                   lastContentSize: CGSize(width: 300, height: 100)) == false,
                     "an ordinary rebuild leaves the strip where it was left")
        suite.expect(ShelfScrollStart.origin(rightToLeft: true, documentWidth: 900, visibleWidth: 300) == 600
                && ShelfScrollStart.origin(rightToLeft: false, documentWidth: 900, visibleWidth: 300) == 0
                && ShelfScrollStart.origin(rightToLeft: true, documentWidth: 200, visibleWidth: 300) == 0,
                     "a mirrored strip opens at its right end, and never past x = 0")
        suite.expect(ShelfTileLayout.sidewaysTileFrame(index: 0, rows: 2, tileSize: mirrorTile,
                                                       spacing: 10, inset: 4, mirroredIn: 276).minX == 194,
                     "the island's sideways grid answers the same edge")
        suite.expect(ShelfTileLayout.rowCount(contentHeight: 140, tileHeight: 88, spacing: 10, inset: 4) == 1
               && ShelfTileLayout.rowCount(contentHeight: 194, tileHeight: 88, spacing: 10, inset: 4) == 2
               && ShelfTileLayout.rowCount(contentHeight: 0, tileHeight: 88, spacing: 10, inset: 4) == 1,
               "a sideways shelf fits as many rows as the island's height holds, never fewer than one")
        suite.expect(ShelfTileLayout.sidewaysTileFrame(index: 1, rows: 2, tileSize: revealTile, spacing: 10, inset: 4)
               == CGRect(x: 4, y: 102, width: 78, height: 88)
               && ShelfTileLayout.sidewaysTileFrame(index: 2, rows: 2, tileSize: revealTile, spacing: 10, inset: 4)
               == CGRect(x: 92, y: 4, width: 78, height: 88)
               && ShelfTileLayout.sidewaysTileFrame(index: 3, rows: 1, tileSize: revealTile, spacing: 10, inset: 4)
               == CGRect(x: 268, y: 4, width: 78, height: 88),
               "a sideways shelf fills each column top to bottom before starting the next")
        suite.expect(ShelfTileLayout.sidewaysDocumentSize(itemCount: 3, rows: 1, visibleSize: .zero,
                                                          tileSize: revealTile, spacing: 10, inset: 4)
               == CGSize(width: 262, height: 96)
               && ShelfTileLayout.sidewaysDocumentSize(itemCount: 3, rows: 2, visibleSize: CGSize(width: 424, height: 240),
                                                       tileSize: revealTile, spacing: 10, inset: 4)
               == CGSize(width: 424, height: 240),
               "a sideways strip laid out before it has a size still covers its tiles, and fills the visible area once it has one")

        let singleScreen = [ShelfEdgeScreen(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080))]
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 10, y: 500), screens: singleScreen,
                                          distance: 24)?.edge == .left,
               "a point near the left edge of the only screen is a left-edge match")
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 1910, y: 500), screens: singleScreen,
                                          distance: 24)?.edge == .right,
               "a point near the right edge of the only screen is a right-edge match")
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 960, y: 500), screens: singleScreen,
                                          distance: 24) == nil,
               "a point in the middle of the screen matches no edge")

        let sideBySide = [ShelfEdgeScreen(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                          visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080)),
                          ShelfEdgeScreen(frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080),
                                          visibleFrame: CGRect(x: 1920, y: 0, width: 1920, height: 1080))]
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 1918, y: 500), screens: sideBySide,
                                          distance: 24) == nil,
               "a seam shared by two adjacent screens counts as neither screen's own edge")
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 10, y: 500), screens: sideBySide,
                                          distance: 24)?.edge == .left,
               "the true outer left edge of the first screen still matches with a second screen present")
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 3830, y: 500), screens: sideBySide,
                                          distance: 24)?.edge == .right,
               "the true outer right edge of the second screen still matches")

        let leftDockScreen = [ShelfEdgeScreen(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                              visibleFrame: CGRect(x: 70, y: 0, width: 1850, height: 1080))]
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 30, y: 500), screens: leftDockScreen,
                                          distance: 200) == nil,
               "a point resting inside a left-mounted Dock's reserved margin does not trigger a peek")
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 150, y: 500), screens: leftDockScreen,
                                          distance: 200)?.edge == .left,
               "a point past the Dock's margin, still within the trigger distance, matches normally")
        let rightDockScreen = [ShelfEdgeScreen(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                               visibleFrame: CGRect(x: 0, y: 0, width: 1850, height: 1080))]
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 1890, y: 500), screens: rightDockScreen,
                                          distance: 200) == nil,
               "a point resting inside a right-mounted Dock's reserved margin does not trigger a peek")
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 1770, y: 500), screens: rightDockScreen,
                                          distance: 200)?.edge == .right,
               "a point past the right Dock's margin, still within the trigger distance, matches normally")
        let noDockScreen = [ShelfEdgeScreen(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                            visibleFrame: CGRect(x: 0, y: 40, width: 1920, height: 1040))]
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 10, y: 500), screens: noDockScreen,
                                          distance: 200)?.edge == .left,
               "a Dock or menu bar that only narrows the visible frame vertically (bottom Dock, menu bar) leaves left/right matching unaffected")

        let leftMatch = ShelfEdgeMatch(edge: .left, screen: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        suite.expect(ShelfEdgeDragSupport.stillNear(leftMatch, point: CGPoint(x: 30, y: 500), distance: 40),
               "a point within the wider retreat distance of the peeking edge is still near it")
        suite.expect(!ShelfEdgeDragSupport.stillNear(leftMatch, point: CGPoint(x: 960, y: 500), distance: 40),
               "a point back in the middle of the screen is no longer near the peeking edge")
        suite.expect(!ShelfEdgeDragSupport.stillNear(leftMatch, point: CGPoint(x: 1910, y: 500), distance: 40),
               "a point near the right side of the same screen does not count as still near a left-edge peek")

        suite.expect(ShelfEdgeDragSupport.hasDwelled(since: 100.0, now: 100.16, required: 0.15),
               "a dwell longer than the required duration counts as sustained")
        suite.expect(!ShelfEdgeDragSupport.hasDwelled(since: 100.0, now: 100.05, required: 0.15),
               "a dwell shorter than the required duration does not count yet")

        suite.expect(ShelfEdgeDragSupport.triggerDistance == 200 && ShelfEdgeDragSupport.retreatDistance == 330
               && ShelfEdgeDragSupport.dwell == 0.15,
               "the shipped trigger distance, retreat distance, and dwell are pinned, so a future retune has to update this test")
        suite.expect(ShelfEdgeDragSupport.match(at: CGPoint(x: 1918, y: 500), screens: sideBySide,
                                          distance: ShelfEdgeDragSupport.triggerDistance) == nil,
               "the seam stays safe at the shipped trigger distance, not just the smaller distance the earlier cases use")
        let shippedLeftMatch = ShelfEdgeMatch(edge: .left, screen: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        // x: 100 sits safely inside the peeking panel's own on-screen strip
        // (ShelfView.panelWidth / 3, rounded: 304 / 3 ≈ 101), which the
        // retreat check relies on covering instead of a separate panel-frame
        // check.
        suite.expect(ShelfEdgeDragSupport.stillNear(shippedLeftMatch, point: CGPoint(x: 100, y: 500),
                                              distance: ShelfEdgeDragSupport.retreatDistance),
               "the shipped retreat distance comfortably covers the peeking panel's own on-screen strip")

        // MARK: Shelf tile click (#4433)

        ShelfDragCompletionTests.tileClickOpening(suite)

        func tileClick(_ clickCount: Int, isBatch: Bool = false,
                       holdsFile: Bool = false, extending: Bool = false) -> ShelfTileClickAction {
            ShelfInteractionSupport.tileClickAction(clickCount: clickCount,
                                                    isBatch: isBatch,
                                                    holdsFile: holdsFile,
                                                    modifiers: extending ? [.shift] : [])
        }
        suite.expect(tileClick(1, holdsFile: true) == .toggleSelection,
               "one click on a file tile only selects it")
        suite.expect(tileClick(2, holdsFile: true) == .openFile,
               "a double click on a file tile opens the file")
        suite.expect(tileClick(2, holdsFile: true, extending: true) == .extendSelection,
               "shift keeps a double click a selection gesture")
        suite.expect(tileClick(2) == .toggleSelection,
               "a link keeps its own double click behaviour, with no file to open")
        suite.expect(tileClick(2, isBatch: true, holdsFile: true) == .toggleBatchExpansion,
               "a pile still expands on a double click instead of opening its files")
        suite.expect(tileClick(1, isBatch: true) == .toggleSelection,
               "one click on a pile still selects it")
        suite.expect(tileClick(1, isBatch: true, extending: true) == .extendSelection,
               "shift still extends a pile's selection on one click")
        suite.expect(tileClick(3, holdsFile: true) == .ignore,
               "the third mouse-up of a triple click does not open the file again")
        suite.expect(tileClick(4, holdsFile: true) == .ignore,
               "a longer click sequence does not open the file on every extra click")
        suite.expect(tileClick(3, holdsFile: true, extending: true) == .extendSelection,
               "shift still keeps a longer click sequence a selection gesture")

        // MARK: Shelf dock drag support

        suite.expect(ShelfDockDragSupport.dwell == 0.15, "dock drag dwell is 150ms")
        suite.expect(ShelfDockDragSupport.triggerMargin == 16, "dock trigger margin is 16pt")
        suite.expect(ShelfDockDragSupport.retreatMargin == 32, "dock retreat margin is 32pt")

        let testAnchor = CGRect(x: 1200, y: 954, width: 28, height: 28)
        let testPill = CGRect(x: 1178, y: 920, width: 72, height: 30)
        let testCard = CGRect(x: 1094, y: 690, width: 240, height: 260)
        let testScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)

        let resolvedTrigger = ShelfDockDragSupport.triggerFrame(pillFrame: testPill,
                                                               anchorFrame: testAnchor,
                                                               screenFrame: testScreen)
        suite.expect(resolvedTrigger != nil, "trigger frame resolves with pill and anchor")
        if let trigger = resolvedTrigger {
            suite.expect(trigger.minX == testPill.minX - 16, "trigger frame left margin")
            suite.expect(trigger.maxX == testPill.maxX + 16, "trigger frame right margin")
            suite.expect(trigger.minY == testPill.minY - 16, "trigger frame bottom margin")
            suite.expect(trigger.maxY == testAnchor.maxY, "trigger frame top margin covers menu bar anchor")
        }

        let fallbackTrigger = ShelfDockDragSupport.triggerFrame(pillFrame: nil,
                                                                anchorFrame: testAnchor,
                                                                screenFrame: testScreen)
        suite.expect(fallbackTrigger != nil, "trigger frame resolves with anchor alone")

        suite.expect(ShelfDockDragSupport.triggerFrame(pillFrame: nil, anchorFrame: nil, screenFrame: testScreen) == nil,
               "trigger frame returns nil when neither pill nor anchor is available")

        // MARK: Shelf dock placement

        let placementDomain = "com.vorssaint.tests.shelf-dock-placement"
        let placementDefaults = UserDefaults(suiteName: placementDomain)!
        placementDefaults.removePersistentDomain(forName: placementDomain)
        defer { placementDefaults.removePersistentDomain(forName: placementDomain) }
        for (key, value) in AppFeature.availabilityDefaults { placementDefaults.set(value, forKey: key) }
        placementDefaults.set(false, forKey: DefaultsKey.notchEnabled)
        suite.expect(ShelfDockPlacement.current(in: placementDefaults) == .menuBar,
                     "an unset placement keeps the shelf under the menu bar icon")
        placementDefaults.set("elsewhere", forKey: DefaultsKey.shelfDockPlacement)
        suite.expect(ShelfDockPlacement.current(in: placementDefaults) == .menuBar,
                     "an unknown placement falls back to the menu bar icon")
        placementDefaults.set(ShelfDockPlacement.topCenter.rawValue, forKey: DefaultsKey.shelfDockPlacement)
        suite.expect(ShelfDockPlacement.current(in: placementDefaults) == .topCenter,
                     "the top center placement applies while the Dynamic Island is off")
        placementDefaults.set(true, forKey: DefaultsKey.notchEnabled)
        suite.expect(NotchSupport.isEnabled(in: placementDefaults)
                     && ShelfDockPlacement.current(in: placementDefaults) == .menuBar,
                     "the Dynamic Island keeps the top center, so the shelf stays under the icon")

        let dockVisible = CGRect(x: 0, y: 0, width: 1512, height: 950)
        let badgeSize = CGSize(width: 180, height: 40)
        let dockAnchor = CGRect(x: 1200, y: 954, width: 28, height: 28)
        let underIcon = ShelfDockPlacement.menuBar.frame(size: badgeSize, visible: dockVisible, safeTop: 950, anchor: dockAnchor)
        suite.expect(underIcon == CGRect(x: 1124, y: 906, width: 180, height: 40),
                     "menu bar placement centers under the icon, got \(underIcon)")
        let topCenter = ShelfDockPlacement.topCenter.frame(size: badgeSize, visible: dockVisible, safeTop: 950, anchor: dockAnchor)
        suite.expect(topCenter == CGRect(x: 666, y: 906, width: 180, height: 40),
                     "top center placement ignores the icon and centers on the screen, got \(topCenter)")
        let noIcon = ShelfDockPlacement.menuBar.frame(size: badgeSize, visible: dockVisible, safeTop: 950, anchor: nil)
        suite.expect(noIcon.minX == 1320, "without an icon the menu bar placement keeps the right corner, got \(noIcon)")
        let edgeIcon = ShelfDockPlacement.menuBar.frame(size: badgeSize, visible: dockVisible, safeTop: 950,
                                                        anchor: CGRect(x: 1500, y: 954, width: 28, height: 28))
        suite.expect(edgeIcon.maxX == 1504, "an icon at the edge is clamped on screen, got \(edgeIcon)")
        // Full screen or a hidden menu bar: the visible frame reaches the top of
        // a notched 982-point screen whose safe area starts 32 points down.
        let fullVisible = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notchedBadge = ShelfDockPlacement.topCenter.frame(size: badgeSize, visible: fullVisible, safeTop: 950,
                                                              anchor: dockAnchor)
        suite.expect(notchedBadge.maxY == 950, "the top center badge stays below the notch, got \(notchedBadge)")
        let fullPill = ShelfDockPlacement.menuBar.frame(size: badgeSize, visible: fullVisible, safeTop: 950,
                                                        anchor: dockAnchor)
        suite.expect(fullPill.maxY == 978, "the pill under the icon keeps its place, got \(fullPill)")

        suite.expect(ShelfDockDragSupport.isPointNearDock(point: CGPoint(x: 1200, y: 930),
                                                   isProximate: false,
                                                   panelFrame: testPill,
                                                   anchorFrame: testAnchor,
                                                   screenFrame: testScreen),
               "point over the collapsed pill is near dock")

        suite.expect(!ShelfDockDragSupport.isPointNearDock(point: CGPoint(x: 1200, y: 800),
                                                    isProximate: false,
                                                    panelFrame: testPill,
                                                    anchorFrame: testAnchor,
                                                    screenFrame: testScreen),
               "point 120pt below the pill is outside the calibrated trigger area")
        suite.expect(!ShelfDockDragSupport.isPointNearDock(point: CGPoint(x: 1050, y: 930),
                                                    isProximate: false,
                                                    panelFrame: testPill,
                                                    anchorFrame: testAnchor,
                                                    screenFrame: testScreen),
               "point 150pt to the left of the pill is outside the calibrated trigger area")

        suite.expect(ShelfDockDragSupport.isPointNearDock(point: CGPoint(x: 1200, y: 800),
                                                   isProximate: true,
                                                   panelFrame: testCard,
                                                   anchorFrame: testAnchor,
                                                   screenFrame: testScreen),
               "point inside the expanded card is near dock when proximate")
        suite.expect(ShelfDockDragSupport.isPointNearDock(point: CGPoint(x: 1080, y: 800),
                                                   isProximate: true,
                                                   panelFrame: testCard,
                                                   anchorFrame: testAnchor,
                                                   screenFrame: testScreen),
               "point within retreat margin of expanded card remains near dock")
        suite.expect(!ShelfDockDragSupport.isPointNearDock(point: CGPoint(x: 1000, y: 800),
                                                    isProximate: true,
                                                    panelFrame: testCard,
                                                    anchorFrame: testAnchor,
                                                    screenFrame: testScreen),
               "point outside retreat margin of expanded card leaves near dock")

        suite.expect(!ShelfDockDragSupport.hasDwelled(since: 100.0, now: 100.08, required: 0.15),
               "short drag pass under 150ms does not count as dwelled")
        suite.expect(ShelfDockDragSupport.hasDwelled(since: 100.0, now: 100.16, required: 0.15),
               "sustained hover over 150ms counts as dwelled")
        let shelfServiceSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Shelf/ShelfService.swift",
            encoding: .utf8)) ?? ""
        let dockedWatchdog = shelfServiceSource
            .components(separatedBy: "private func startDockedWatchdog()")
            .dropFirst().first?.components(separatedBy: "\n    private func ").first ?? ""
        suite.expect(dockedWatchdog.contains("updateDockedProximity(")
                && dockedWatchdog.contains("handleDragForEdge(at:"),
               "the drag watchdog finishes dock and edge dwells after pointer movement stops")
        let explicitShelfClose = shelfServiceSource
            .components(separatedBy: "func close()")
            .dropFirst().first?.components(separatedBy: "\n    func noteInteraction").first ?? ""
        let ordinaryShelfHide = shelfServiceSource
            .components(separatedBy: "func hide()")
            .dropFirst().first?.components(separatedBy: "\n    func close").first ?? ""
        let shelfViewSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Shelf/ShelfView.swift",
            encoding: .utf8)) ?? ""
        let dockedShelfViewSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Shelf/ShelfDropZoneView.swift",
            encoding: .utf8)) ?? ""
        suite.expect(explicitShelfClose.contains("DefaultsKey.shelfClearOnClose")
                && explicitShelfClose.contains("clear()")
                && explicitShelfClose.contains("hide()")
                && !ordinaryShelfHide.contains("DefaultsKey.shelfClearOnClose"),
               "only an explicit shelf close consults the optional clearing preference")
        suite.expect(shelfViewSource.contains("onDismiss ?? { shelf.close() }")
                && dockedShelfViewSource.contains("onDismiss: { shelf.collapseDocked() }"),
               "the floating close clears when requested while docked collapse keeps items")

        let shelfFile = ShelfPersistedItem(id: UUID(), kind: .file, title: "notes.pdf",
                                           path: "/tmp/notes.pdf")
        let shelfText = ShelfPersistedItem(id: UUID(), kind: .text, title: "Hello", text: "Hello world")
        let shelfLink = ShelfPersistedItem(id: UUID(), kind: .link, title: "example.com",
                                           url: "https://example.com/page")
        let shelfRoundTrip = [shelfFile, shelfText, shelfLink,
                              ShelfPersistedItem(id: UUID(), kind: .batch, title: "batch",
                                                 children: [shelfFile, shelfText])]
        if let encoded = try? JSONEncoder().encode(shelfRoundTrip),
           let decoded = try? JSONDecoder().decode([ShelfPersistedItem].self, from: encoded) {
            suite.expect(decoded == shelfRoundTrip, "shelf items survive an encode and decode round trip")
        } else {
            suite.expect(false, "shelf items must encode and decode")
        }

        // Every field at once, none left at its default. `CodingKeys` is written
        // out by hand next to the stored properties, and a property missing from
        // it is silently dropped by both the custom decoder and the synthesized
        // encoder, so a ninth field added without a case would stop being saved
        // and read with nothing else complaining.
        let shelfFullItem = ShelfPersistedItem(id: UUID(), kind: .file, title: "t", text: "x",
                                               url: "https://example.com/u", path: "/tmp/p",
                                               bookmark: Data([1]), children: [], pinned: true)
        let shelfFullRound = (try? JSONEncoder().encode(shelfFullItem))
            .flatMap { try? JSONDecoder().decode(ShelfPersistedItem.self, from: $0) }
        suite.expect(shelfFullRound == shelfFullItem,
               "every persisted shelf field survives an encode and decode round trip")

        suite.expect(ShelfPersistedItem(id: UUID(), kind: .text, title: "t", text: "t", pinned: false).pinned == nil
                && (try? JSONDecoder().decode(ShelfPersistedItem.self,
                                              from: Data(#"{"kind":"text","text":"t"}"#.utf8)))?.pinned == nil,
               "an unpinned shelf item and a store written before pins both read as unpinned")
        let pinnedShelfText = ShelfPersistedItem(id: UUID(), kind: .text, title: "Hello",
                                                 text: "Hello world", pinned: true)
        suite.expect(ShelfPersistenceSupport.sanitized([pinnedShelfText]) { _ in true } == [pinnedShelfText],
               "a pinned shelf item keeps its pin through restore")
        let pinnedShelfBatch = ShelfPersistedItem(id: UUID(), kind: .batch, title: "batch",
                                                  children: [shelfFile, shelfText], pinned: true)
        suite.expect(ShelfPersistenceSupport.sanitized([pinnedShelfBatch]) { _ in true } == [pinnedShelfBatch]
                && ShelfPersistenceSupport.sanitized([pinnedShelfBatch]) { _ in false }.first?.pinned == true,
               "a pinned shelf pile keeps its pin, and passes it to the item it collapses to")
        suite.expect(ShelfPersistenceSupport.sanitized([shelfFile, shelfText, shelfLink]) { _ in true }
                   == [shelfFile, shelfText, shelfLink],
               "healthy shelf items pass sanitizing untouched")
        suite.expect(ShelfPersistenceSupport.sanitized([shelfFile, shelfText]) { _ in false } == [shelfText],
               "shelf files that no longer exist are dropped at load")
        let bookmarkedShelfFile = ShelfPersistedItem(id: shelfFile.id, kind: .file,
                                                     title: "notes.pdf", path: "/tmp/notes.pdf",
                                                     bookmark: Data([1, 2, 3]))
        let unverified = ShelfPersistenceSupport.sanitized(
            [bookmarkedShelfFile],
            fileExists: { $0 == "/tmp/moved/renamed.pdf" },
            resolveBookmark: { _ in "/tmp/moved/renamed.pdf" })
        suite.expect(unverified == [bookmarkedShelfFile],
               "an unverifiable move keeps the saved item unchanged for a later retry")
        suite.expect(ShelfPersistenceSupport.sanitized(
                   [bookmarkedShelfFile],
                   fileExists: { _ in false },
                   resolveBookmark: { _ in "/tmp/also-gone.pdf" })
                   .isEmpty,
               "a bookmark that resolves to another dead path still drops the item")
        suite.expect(ShelfPersistenceSupport.sanitized(
                   [bookmarkedShelfFile],
                   fileExists: { $0 == "/tmp/notes.pdf" },
                   resolveBookmark: { _ in
                       suite.expect(false, "a living shelf path never pays for bookmark resolution")
                       return nil
                   }).first?.path == "/tmp/notes.pdf",
               "a living shelf file keeps its path without touching the bookmark")
        suite.expect(ShelfPersistenceSupport.unmountedVolumeRoot(of: "/Volumes/NAS/docs/a.txt") == "/Volumes/NAS",
               "files under /Volumes report their volume root")
        suite.expect(ShelfPersistenceSupport.unmountedVolumeRoot(of: "/Users/me/a.txt") == nil,
               "boot volume files have no volume root to wait for")
        suite.expect(ShelfPersistenceSupport.sanitized(
                   [ShelfPersistedItem(id: UUID(), kind: .text, title: "", text: "  \n ")]) { _ in true }
                   .isEmpty,
               "whitespace-only shelf text is dropped at load")
        suite.expect(ShelfPersistenceSupport.sanitized(
                   [ShelfPersistedItem(id: UUID(), kind: .link, title: "x", url: "not a url##"),
                    ShelfPersistedItem(id: UUID(), kind: .link, title: "x", url: "file:///etc/hosts"),
                    ShelfPersistedItem(id: UUID(), kind: .link, title: "x", url: "relative/path")]) { _ in true }
                   .isEmpty,
               "invalid, file and schemeless shelf links are dropped at load")
        let shelfBatch = ShelfPersistedItem(id: UUID(), kind: .batch, title: "batch",
                                            children: [shelfFile, shelfText])
        suite.expect(ShelfPersistenceSupport.sanitized([shelfBatch]) { _ in false } == [shelfText],
               "a shelf batch left with one child collapses to that child")
        suite.expect(ShelfPersistenceSupport.sanitized(
                   [ShelfPersistedItem(id: UUID(), kind: .batch, title: "batch",
                                       children: [shelfFile])]) { _ in false }
                   .isEmpty,
               "a shelf batch left empty is dropped")
        let oversizedShelf = (0..<(ShelfPersistenceSupport.maxLeaves + 20)).map { index in
            ShelfPersistedItem(id: UUID(), kind: .text, title: "t\(index)", text: "t\(index)")
        }
        suite.expect(ShelfPersistenceSupport.sanitized(oversizedShelf) { _ in true }.count
                   == ShelfPersistenceSupport.maxLeaves,
               "shelf restore caps the number of items")
        suite.expect(ShelfPersistenceSupport.boundedLiveText(
            String(repeating: "x", count: ShelfPersistenceSupport.maxTextLength + 1))?.count
                == ShelfPersistenceSupport.maxTextLength
                && ShelfPersistenceSupport.boundedLiveText("  \n") == nil
                && ShelfPersistenceSupport.boundedLiveText(
                    String(repeating: " ", count: ShelfPersistenceSupport.maxTextLength) + "x") == nil,
               "live shelf text follows the same bound and empty policy as restore")
        suite.expect(ShelfPersistenceSupport.canAdd(existingLeaves: 199, newLeaves: 1)
                && !ShelfPersistenceSupport.canAdd(existingLeaves: 200, newLeaves: 1)
                && !ShelfPersistenceSupport.canAdd(existingLeaves: 199, newLeaves: 2),
               "live shelf additions cannot cross the persisted leaf ceiling")
        suite.expect(ShelfPersistenceSupport.discardablePayloadPaths(
            candidatePaths: ["/owned/current.png", "/owned/new.png"],
            referencedPaths: ["/owned/current.png"]) == ["/owned/new.png"],
               "a rejected shelf drop never deletes a payload still referenced by a live item")
        suite.expect(ShelfPersistenceSupport.needsPersistAfterRestore(
            restoredIsEmpty: false, liveItemCount: 1)
                && ShelfPersistenceSupport.needsPersistAfterRestore(
                    restoredIsEmpty: true, liveItemCount: 0)
                && !ShelfPersistenceSupport.needsPersistAfterRestore(
                    restoredIsEmpty: false, liveItemCount: 0),
               "shelf additions made during restore schedule the merged state for persistence")

        suite.expect(ClipboardHistoryBatch.listOwnsCopyShortcut(batchCount: 2)
                   && !ClipboardHistoryBatch.listOwnsCopyShortcut(batchCount: 0),
               "the list only claims command-C over an explicit selection")
        suite.expect(ClipboardHistoryBatch.listOwnsSelectAllShortcut(batchCount: 0, queryIsEmpty: true)
                   && !ClipboardHistoryBatch.listOwnsSelectAllShortcut(batchCount: 0, queryIsEmpty: false)
                   && ClipboardHistoryBatch.listOwnsSelectAllShortcut(batchCount: 1, queryIsEmpty: false),
               "the list claims command-A over a selection or an empty search field")
        suite.expect(ClipboardHistoryBatch.listOwnsDeleteShortcut(batchCount: 2)
                   && !ClipboardHistoryBatch.listOwnsDeleteShortcut(batchCount: 0),
               "the list only claims command-delete over an explicit selection")
        suite.expect(String(format: FeatureStrings.clipboard(.enUS).deleteSelectedFormat, 3) == "Delete 3",
               "English bulk delete string formats count correctly")
        suite.expect(String(format: FeatureStrings.clipboard(.ptBR).deleteSelectedFormat, 3) == "Apagar 3",
               "Portuguese bulk delete string formats count correctly")

        // The switcher's header names the app and then the window under it. A
        // window titled after its own app made that header say the same word
        // twice, which reads as a bug. The model already knew the rule the
        // other way round, in displaySubtitle, and now the header asks it too.
        func switcherItem(title: String, appName: String, windowID: CGWindowID?) -> SwitcherItem {
            SwitcherItem(id: "\(appName).\(title)", title: title, appName: appName,
                         pid: 1, windowOwnerPID: 1, windowID: windowID,
                         isOnScreen: true, isAppHidden: false, isMinimized: false,
                         isFullscreen: false, isOnHiddenSpace: false, frame: .zero)
        }
        let sameName = switcherItem(title: "Example App", appName: "Example App", windowID: 7)
        suite.expect(sameName.windowDetail(noOpenWindow: "No window") == nil,
               "the header says nothing under an app whose window carries the app's own name")
        let realTitle = switcherItem(title: "Untitled.txt", appName: "TextEdit", windowID: 7)
        suite.expect(realTitle.windowDetail(noOpenWindow: "No window") == "Untitled.txt",
               "a window with a name of its own still gets its line")
        let noWindow = switcherItem(title: "", appName: "Finder", windowID: nil)
        suite.expect(noWindow.windowDetail(noOpenWindow: "No window") == "No window",
               "an app with nothing open still says so")
        let cased = switcherItem(title: "example app", appName: "Example App", windowID: 7)
        suite.expect(cased.windowDetail(noOpenWindow: "No window") == nil,
               "the same name in another case is still the same name")


        // MARK: Shelf tile tooltip

        let tooltipStrings = ShelfTooltipStrings(itemsFormat: "%d items", itemsFew: "%d items",
                                                 imageSingular: "%d image", imageFew: "%d images",
                                                 imagePlural: "%d images",
                                                 fileSingular: "%d file", fileFew: "%d files",
                                                 filePlural: "%d files",
                                                 noteSingular: "%d note", noteFew: "%d notes",
                                                 notePlural: "%d notes",
                                                 linkSingular: "%d link", linkFew: "%d links",
                                                 linkPlural: "%d links",
                                                 agreement: .oneAndMany)
        // Russian agrees a noun with the number in front of it three ways, and
        // the rule is the number's last digits, not its size: 1 and 21 take the
        // first, 2 and 22 the middle, 11 and 25 the last. A two-way choice put
        // "2 файлов" on screen, which a reader sees as a mistake.
        let slavicStrings = ShelfTooltipStrings(itemsFormat: "many", itemsFew: "few",
                                                imageSingular: "one", imageFew: "few",
                                                imagePlural: "many",
                                                fileSingular: "one", fileFew: "few",
                                                filePlural: "many",
                                                noteSingular: "one", noteFew: "few",
                                                notePlural: "many",
                                                linkSingular: "one", linkFew: "few",
                                                linkPlural: "many",
                                                agreement: .byLastDigits)
        for (count, wanted) in [(1, ShelfTooltipStrings.Form.one), (2, .few), (4, .few), (5, .many),
                                (11, .many), (12, .many), (14, .many), (15, .many),
                                (21, .one), (22, .few), (25, .many), (101, .one), (111, .many)] {
            suite.expect(slavicStrings.form(for: count) == wanted,
                   "a language with a middle form asks for the right one at \(count)")
        }
        for count in [1, 2, 5, 11, 21, 22] {
            let wanted: ShelfTooltipStrings.Form = count == 1 ? .one : .many
            suite.expect(tooltipStrings.form(for: count) == wanted,
                   "a language without a middle form still only chooses between one and many at \(count)")
        }
        // Slovak has the same three forms but reads the whole number, not its
        // last digits: 21 and 22 stay with the last form, where Russian moves
        // them back to the first and the middle. Borrowing the Russian rule
        // put "21 súbor" and "22 súbory" on screen.
        let slovakStrings = ShelfTooltipStrings(itemsFormat: "many", itemsFew: "few",
                                                imageSingular: "one", imageFew: "few",
                                                imagePlural: "many",
                                                fileSingular: "one", fileFew: "few",
                                                filePlural: "many",
                                                noteSingular: "one", noteFew: "few",
                                                notePlural: "many",
                                                linkSingular: "one", linkFew: "few",
                                                linkPlural: "many",
                                                agreement: .byWholeNumber)
        for (count, wanted) in [(1, ShelfTooltipStrings.Form.one), (2, .few), (4, .few), (5, .many),
                                (11, .many), (14, .many), (21, .many), (22, .many),
                                (25, .many), (101, .many), (111, .many)] {
            suite.expect(slovakStrings.form(for: count) == wanted,
                   "a language that reads the whole number asks for the right form at \(count)")
        }
        // Arabic reads the last two digits, and its middle slot holds the
        // ordinary plural: three through ten of every hundred ask for it, so
        // 103 and 110 do too, while 11 through 99 go back to the singular noun
        // after the numeral. Two goes with them rather than with three, since
        // the dual is a word of its own and never follows a numeral. Russian's
        // rule would have read wrong from two to ten, and no rule at all read
        // wrong from three to ten.
        let arabicStrings = ShelfTooltipStrings(itemsFormat: "many", itemsFew: "few",
                                               imageSingular: "one", imageFew: "few",
                                               imagePlural: "many",
                                               fileSingular: "one", fileFew: "few",
                                               filePlural: "many",
                                               noteSingular: "one", noteFew: "few",
                                               notePlural: "many",
                                               linkSingular: "one", linkFew: "few",
                                               linkPlural: "many",
                                               agreement: .byLastTwoDigits)
        for (count, wanted) in [(0, ShelfTooltipStrings.Form.many), (1, .one), (2, .many), (3, .few),
                                (10, .few), (11, .many), (25, .many), (99, .many), (100, .many),
                                (101, .many), (103, .few), (110, .few), (111, .many)] {
            suite.expect(arabicStrings.form(for: count) == wanted,
                   "Arabic asks for the right form at \(count)")
        }
        suite.expect(AppLanguage.allCases.filter { $0.countAgreement != .oneAndMany } == [.ru, .sk, .cs, .uk, .ar]
               && AppLanguage.ru.countAgreement == .byLastDigits
               && AppLanguage.uk.countAgreement == .byLastDigits
               && AppLanguage.sk.countAgreement == .byWholeNumber
               && AppLanguage.cs.countAgreement == .byWholeNumber,
               "Russian and Ukrainian use the last digits for agreement, Slovak and Czech use the whole number, Arabic the last two digits")
        let cs = Strings.localized(.cs)
        let czech = ShelfTooltipStrings(
            itemsFormat: cs.shelfTooltipItemsFormat, itemsFew: cs.shelfTooltipItemsFew,
            imageSingular: cs.shelfTooltipImageSingular, imageFew: cs.shelfTooltipImageFew, imagePlural: cs.shelfTooltipImagePlural,
            fileSingular: cs.shelfTooltipFileSingular, fileFew: cs.shelfTooltipFileFew, filePlural: cs.shelfTooltipFilePlural,
            noteSingular: cs.shelfTooltipNoteSingular, noteFew: cs.shelfTooltipNoteFew, notePlural: cs.shelfTooltipNotePlural,
            linkSingular: cs.shelfTooltipLinkSingular, linkFew: cs.shelfTooltipLinkFew, linkPlural: cs.shelfTooltipLinkPlural,
            agreement: AppLanguage.cs.countAgreement)
        expectEqual(ShelfTooltipSupport.text(forPile: .init(images: 1, files: 2), strings: czech),
                    "3 položky: 1 obrázek, 2 soubory", "a small Czech pile uses singular and few forms")
        expectEqual(ShelfTooltipSupport.text(forPile: .init(files: 21, notes: 4, links: 22), strings: czech),
                    "47 položek: 21 souborů, 4 poznámky, 22 odkazů", "Czech counts whole numbers even above twenty")

        expectEqual(ShelfTooltipSupport.text(forFileNamed: "risaPOGCHAMP.gif", resolvedKind: "GIF Image"),
                    "risaPOGCHAMP.gif\nGIF Image",
                    "file tooltip shows the name and the resolved kind on separate lines")
        expectEqual(ShelfTooltipSupport.text(forFileNamed: "mystery.xyz", resolvedKind: nil),
                    "mystery.xyz",
                    "file tooltip falls back to the name alone when the kind lookup failed")
        expectEqual(ShelfTooltipSupport.text(forFileNamed: "mystery.xyz", resolvedKind: ""),
                    "mystery.xyz",
                    "an empty resolved kind is treated the same as no kind at all")

        expectEqual(ShelfTooltipSupport.text(forText: "hello world"),
                    "hello world",
                    "text under the cap is shown unchanged")
        expectEqual(ShelfTooltipSupport.text(forText: "  padded on both sides  "),
                    "padded on both sides",
                    "text tooltip trims the surrounding whitespace the stored payload keeps verbatim")
        let longText = String(repeating: "a", count: 600)
        expectEqual(ShelfTooltipSupport.text(forText: longText),
                    String(repeating: "a", count: ShelfTooltipSupport.textCap) + "…",
                    "text over the cap is truncated to exactly the cap length with a trailing ellipsis")

        expectEqual(ShelfTooltipSupport.text(forLink: URL(string: "https://example.com/a/b?q=1")!),
                    "https://example.com/a/b?q=1",
                    "link tooltip shows the full URL, not just the host the tile's own title shows")

        let emptyBreakdown = ShelfTooltipSupport.breakdown(of: [])
        suite.expect(emptyBreakdown.total == 0,
               "an empty leaf list breaks down to all zero counts")
        expectEqual(ShelfTooltipSupport.text(forPile: emptyBreakdown, strings: tooltipStrings),
                    "0 items",
                    "an empty pile's tooltip does not crash and carries no trailing colon with nothing after it")

        let oneOfEachBreakdown = ShelfTooltipSupport.breakdown(of: [.image, .file, .note, .link])
        suite.expect(oneOfEachBreakdown.images == 1 && oneOfEachBreakdown.files == 1
                   && oneOfEachBreakdown.notes == 1 && oneOfEachBreakdown.links == 1
                   && oneOfEachBreakdown.total == 4,
               "one leaf of each kind counts one of each and totals four")
        expectEqual(ShelfTooltipSupport.text(forPile: oneOfEachBreakdown, strings: tooltipStrings),
                    "4 items: 1 image, 1 file, 1 note, 1 link",
                    "a pile with one of each kind lists all four in a fixed order, each in its singular form")

        let sameKindBreakdown = ShelfTooltipSupport.breakdown(of: [.image, .image, .image])
        expectEqual(ShelfTooltipSupport.text(forPile: sameKindBreakdown, strings: tooltipStrings),
                    "3 items: 3 images",
                    "a pile of only one kind omits the other three from the breakdown entirely")

        let singularPluralBoundary = ShelfTooltipSupport.breakdown(of: [.image, .file, .file, .file])
        expectEqual(ShelfTooltipSupport.text(forPile: singularPluralBoundary, strings: tooltipStrings),
                    "4 items: 1 image, 3 files",
                    "singular and plural forms are chosen per kind, not for the pile as a whole")

        // Loading the saved shelf keeps "nothing saved", "decoded whole",
        // "decoded with entries dropped" and "will not decode" apart. Only a
        // store read whole may be saved over and swept behind.
        suite.expect(ShelfPersistenceSupport.load(nil) == .items([]),
               "no saved shelf blob restores as an empty shelf")
        suite.expect(ShelfPersistenceSupport.load(Data("[]".utf8)) == .items([]),
               "a saved empty shelf restores as an empty shelf")
        suite.expect(ShelfPersistenceSupport.load(Data("not json".utf8)) == .unreadable,
               "an unreadable shelf blob is not an empty shelf")
        suite.expect(ShelfPersistenceSupport.load(Data(#"{"items":[]}"#.utf8)) == .unreadable,
               "a shelf blob that is not a list is not an empty shelf")

        // One bad entry drops only itself: an unknown kind (written by a newer
        // build) and a missing optional field must not cost the whole shelf.
        // The list that comes back is `.partial`, never `.items`: the dropped
        // entry's payload file is still on disk and the blob still points at
        // it, so the caller must not save over the store or sweep behind it.
        let mixedShelfBlob = Data("""
        [{"id":"8B3E1C2A-0000-4000-8000-000000000001","kind":"text","title":"keep","text":"body"},
         {"id":"8B3E1C2A-0000-4000-8000-000000000002","kind":"telepathy","title":"unknown kind"},
         {"kind":"link","title":"no id","url":"https://example.com"}]
        """.utf8)
        var mixedShelfTitles: [String] = []
        if case let .partial(loaded) = ShelfPersistenceSupport.load(mixedShelfBlob) {
            mixedShelfTitles = loaded.map(\.title)
        }
        suite.expect(mixedShelfTitles == ["keep", "no id"],
               "an entry with an unknown kind drops itself and the rest load as "
               + "partial, found \(mixedShelfTitles)")
        suite.expect(ShelfPersistenceSupport.load(Data(#"[{"kind":"telepathy"}]"#.utf8)) == .unreadable,
               "a stored list where no entry survives is unreadable, not empty")

        let wholeShelfBlob = Data("""
        [{"id":"8B3E1C2A-0000-4000-8000-000000000007","kind":"text","title":"a","text":"a"},
         {"id":"8B3E1C2A-0000-4000-8000-000000000008","kind":"batch","title":"pile","children":[
           {"id":"8B3E1C2A-0000-4000-8000-000000000009","kind":"text","title":"b","text":"b"}]}]
        """.utf8)
        var wholeShelfTitles: [String] = []
        if case let .items(loaded) = ShelfPersistenceSupport.load(wholeShelfBlob) {
            wholeShelfTitles = loaded.map(\.title)
        }
        suite.expect(wholeShelfTitles == ["a", "pile"],
               "a store every entry of which decodes loads whole, found \(wholeShelfTitles)")

        // A child that drops itself costs its payload file the same way a
        // top-level entry does, so the depth it sits at must not change the
        // answer: the batch survives with its readable children, and the load
        // is still partial.
        let batchShelfBlob = Data("""
        [{"id":"8B3E1C2A-0000-4000-8000-000000000003","kind":"batch","title":"pile","children":[
           {"id":"8B3E1C2A-0000-4000-8000-000000000004","kind":"text","title":"a","text":"a"},
           {"id":"8B3E1C2A-0000-4000-8000-000000000005","kind":"telepathy","title":"b"},
           {"id":"8B3E1C2A-0000-4000-8000-000000000006","kind":"text","title":"c","text":"c"}]}]
        """.utf8)
        var batchShelfChildTitles: [String] = []
        if case let .partial(loaded) = ShelfPersistenceSupport.load(batchShelfBlob) {
            batchShelfChildTitles = (loaded.first?.children ?? []).map(\.title)
        }
        suite.expect(batchShelfChildTitles == ["a", "c"],
               "a bad child drops itself, its batch survives and the store loads as "
               + "partial, found \(batchShelfChildTitles)")

        // The sweep decision lives in ShelfService, which `--test` does not
        // compile, so it is pinned by shape: restore may reach the payload
        // sweep only past the guard that a store read whole has to pass. A
        // `.partial` store's dropped entries still own files in that
        // directory, and the blob it kept still points at them.
        let restoreItemsBody = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Shelf/ShelfService.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "private func restoreItems()")
            .dropFirst().first?
            .components(separatedBy: "\n    private func ").first ?? ""
        let pastRestoreGuard = restoreItemsBody
            .components(separatedBy: "guard case .items = store else { return }")
        suite.expect(pastRestoreGuard.count == 2
                && !pastRestoreGuard[0].contains("sweepOwnedFiles(")
                && pastRestoreGuard[1].contains("sweepOwnedFiles("),
               "restore sweeps the shelf's payload files only for a store it read whole")

        // Dragging selected text brings the Shelf's pill in. A window a tiling
        // window manager tracks would list this app on the current space.
        let overlay = OverlayPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40),
                                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        suite.expect(overlay.accessibilitySubrole() == .unknown,
               "a floating overlay describes itself as an undescribed window, so window managers skip it")
        suite.expect(overlay.accessibilityRole() == .window && overlay.isAccessibilityElement(),
               "a floating overlay stays an accessible window for assistive technology")
        let tooltipSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Shelf/ShelfTooltipPopover.swift", encoding: .utf8)) ?? ""
        suite.expect(shelfServiceSource.contains("class KeyableShelfPanel: OverlayPanel")
                && !shelfServiceSource.contains("NSPanel(contentRect")
                && tooltipSource.contains("OverlayPanel(contentRect") && !tooltipSource.contains("NSPanel(contentRect"),
               "every Shelf window, the pill, card, edge peek and item tooltip, is a floating overlay")
    }
}
