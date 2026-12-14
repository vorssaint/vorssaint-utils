// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import UniformTypeIdentifiers

enum WallpaperContract {
    static func run(_ suite: TestSuite) {
        WallpaperPickerContract.run(suite)
        checkApplyOrdering(suite)
        let gallery = WallpaperGalleryLifecycle()
        let firstViewer = UUID()
        let secondViewer = UUID()
        let beforeOpen = gallery.invalidate()
        suite.expect(!gallery.isVisible && !gallery.accepts(beforeOpen),
                     "wallpaper scanning stays unavailable before the gallery opens")
        gallery.begin(firstViewer)
        let firstScan = gallery.invalidate()
        suite.expect(gallery.accepts(firstScan), "the open gallery accepts its current scan")
        gallery.end(firstViewer)
        suite.expect(!gallery.accepts(firstScan), "closing rejects a late scan result")
        gallery.begin(firstViewer)
        let reopenedScan = gallery.invalidate()
        suite.expect(gallery.accepts(reopenedScan) && !gallery.accepts(firstScan),
                     "reopening accepts only the new scan result")
        let replacementScan = gallery.invalidate()
        suite.expect(!gallery.accepts(reopenedScan) && gallery.accepts(replacementScan),
                     "a newer refresh replaces an earlier one")
        gallery.begin(secondViewer)
        let overlappingScan = gallery.invalidate()
        suite.expect(!gallery.end(firstViewer) && gallery.accepts(overlappingScan),
                     "closing the old panel keeps the new panel's scan active")
        suite.expect(gallery.end(secondViewer) && !gallery.accepts(overlappingScan),
                     "closing the last panel cancels its scan")
        gallery.begin(firstViewer)
        gallery.endAll()
        gallery.begin(secondViewer)
        let scanAfterReset = gallery.invalidate()
        suite.expect(!gallery.end(firstViewer) && gallery.accepts(scanAfterReset),
                     "a delayed close from before feature reset cannot cancel a new panel")

        let appleRoot = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("vorssaint-wallpaper-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: appleRoot) }

        try? FileManager.default.createDirectory(at: appleRoot, withIntermediateDirectories: true)
        let still = appleRoot.appendingPathComponent("Plain Blue.png")
        let png = Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
        )!
        try? png.write(to: still)

        let badImage = appleRoot.appendingPathComponent("Broken.png")
        try? Data("not an image".utf8).write(to: badImage)
        let broken = WallpaperSupport.ownEntries(from: [badImage])
        let valid = WallpaperSupport.ownEntries(from: [still])
        suite.expect(FileManager.default.isReadableFile(atPath: badImage.path)
            && WallpaperShuffle.firstDecodableCandidate(in: broken) == nil,
                     "a readable file with an image extension must also decode before shuffle")
        suite.expect(WallpaperShuffle.firstDecodableCandidate(in: broken + valid)?.id == valid.first?.id,
                     "shuffle skips a broken candidate and can still apply a valid one")
        try? FileManager.default.removeItem(at: badImage)

        let thumbs = appleRoot.appendingPathComponent(".thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: thumbs, withIntermediateDirectories: true)
        let thumb = thumbs.appendingPathComponent("Peak.heic")
        try? png.write(to: thumb)

        let made = appleRoot.appendingPathComponent("Peak.madesktop")
        let plist: [String: Any] = ["thumbnailPath": thumb.path]
        let data = try? PropertyListSerialization.data(fromPropertyList: plist,
                                                       format: .xml,
                                                       options: 0)
        try? data?.write(to: made)

        // thumb-only madesktop must not appear (would apply a blurry preview)
        let appleThumbOnly = WallpaperSupport.enumerateAppleEntries(at: appleRoot)
        suite.expect(appleThumbOnly.contains { $0.title == "Plain Blue" && $0.source == .apple },
                     "top-level stills become Apple entries")
        suite.expect(!appleThumbOnly.contains { $0.title == "Peak" },
                     "madesktop without a full-size still is omitted")

        let wallpapers = appleRoot
            .appendingPathComponent(".wallpapers", isDirectory: true)
            .appendingPathComponent("Peak", isDirectory: true)
        try? FileManager.default.createDirectory(at: wallpapers, withIntermediateDirectories: true)
        let fullStill = wallpapers.appendingPathComponent("Peak.heic")
        try? png.write(to: fullStill)

        let apple = WallpaperSupport.enumerateAppleEntries(at: appleRoot)
        suite.expect(apple.contains {
            $0.title == "Peak" && $0.source == .apple
                && $0.imageURL.path == fullStill.path
                && $0.previewURL.path == thumb.path
        }, "madesktop with a full-size still uses the still and keeps the thumb as preview")

        let ownFolder = appleRoot.appendingPathComponent("Mine", isDirectory: true)
        try? FileManager.default.createDirectory(at: ownFolder, withIntermediateDirectories: true)
        let ownImage = ownFolder.appendingPathComponent("shot.jpg")
        try? png.write(to: ownImage)
        let own = WallpaperSupport.ownEntries(from: WallpaperSupport.images(inFolder: ownFolder))
        suite.expect(own.count == 1 && own[0].source == .own && own[0].title == "shot",
                     "folder scans produce own entries")

        let ownFromRoots = WallpaperSupport.ownEntries(in: [ownFolder, ownImage], excluding: []) { true }
        suite.expect(ownFromRoots == own, "shuffle and gallery scans deduplicate overlapping sources")
        let ownPath = ownImage.standardizedFileURL.path
        let hidden = WallpaperSupport.ownEntries(in: [ownFolder, ownImage], excluding: [ownPath]) { true }
        suite.expect(hidden.isEmpty, "a picture hidden from the gallery is excluded from folder and file scans")

        // packages (Photos Library style) must not be walked
        let package = ownFolder.appendingPathComponent("Library.photoslibrary", isDirectory: true)
        let nested = package.appendingPathComponent("originals", isDirectory: true)
        try? FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let buried = nested.appendingPathComponent("hidden.jpg")
        try? png.write(to: buried)
        // mark as package the way Finder does for bundles
        var values = URLResourceValues()
        values.isPackage = true
        var packageURL = package
        try? packageURL.setResourceValues(values)
        let withoutPackage = WallpaperSupport.images(inFolder: ownFolder)
        suite.expect(withoutPackage.count == 1 && withoutPackage[0].lastPathComponent == "shot.jpg",
                     "folder scans skip package contents")

        var cancelledChecks = 0
        let cancelled = WallpaperSupport.images(inFolder: ownFolder) {
            cancelledChecks += 1
            return cancelledChecks < 2
        }
        suite.expect(cancelled.isEmpty && cancelledChecks >= 2,
                     "folder scans stop when shouldContinue becomes false")

        let merged = WallpaperSupport.merge(apple: apple, own: own)
        suite.expect(WallpaperSupport.filtered(merged, by: .all).count == merged.count,
                     "all keeps every entry")
        suite.expect(WallpaperSupport.filtered(merged, by: .gallery).allSatisfy { $0.source == .own },
                     "own filter keeps only own entries")
        suite.expect(WallpaperSupport.filtered(merged, by: .apple).allSatisfy { $0.source == .apple },
                     "apple filter keeps only Apple entries")

        let active = Set([fullStill.standardizedFileURL.path])
        suite.expect(WallpaperShuffle.candidates(in: merged, filter: .apple, currentPaths: active)
            .map(\.title) == ["Plain Blue"], "Apple shuffle picks another Apple wallpaper")
        suite.expect(WallpaperShuffle.candidates(in: merged, filter: .gallery, currentPaths: active) == own,
                     "Gallery shuffle uses the chosen source even if the current wallpaper is Apple")
        suite.expect(WallpaperShuffle.candidates(in: merged, filter: .all, currentPaths: active).count == merged.count - 1,
                     "All shuffle uses both sources and skips the current wallpaper")
        suite.expect(WallpaperShuffle.candidates(in: merged, filter: .gallery, currentPaths: [ownPath]).isEmpty,
                     "a source with only the current picture does not change the wallpaper")
        suite.expect(WallpaperShuffle.candidates(in: merged, filter: .gallery, currentPaths: active.union([ownPath])) == own,
                     "a picture already on one display can still change the other displays")

        let manyImages = WallpaperSupport.ownEntries(from: (1...30).map {
            ownFolder.appendingPathComponent("\($0).png")
        })
        suite.expect(WallpaperShuffle.candidates(in: manyImages, filter: .gallery, currentPaths: []) == manyImages,
                     "the shuffle pool includes wallpapers beyond the first gallery page")
        suite.expect(WallpaperShuffle.validatedMinutes(17) == 17
            && WallpaperShuffle.validatedMinutes(0) == 30
            && WallpaperShuffle.validatedMinutes(Int.max) == 30,
                     "custom minute preferences survive a reload and invalid values use the default")
        checkAppearanceSelection(suite, root: appleRoot, darkFolder: ownFolder, png: png)
        checkFolderAssignments(suite, folder: ownFolder)

        suite.expect(WallpaperSupport.targetScreenIDs(allDisplays: true,
                                                      screenIDs: [1, 2, 3],
                                                      pointerScreenID: 2) == [1, 2, 3],
                     "all displays returns every screen id")
        suite.expect(WallpaperSupport.targetScreenIDs(allDisplays: false,
                                                      screenIDs: [1, 2, 3],
                                                      pointerScreenID: 2) == [2],
                     "single display prefers the pointer screen")
        suite.expect(WallpaperSupport.targetScreenIDs(allDisplays: false,
                                                      screenIDs: [1, 2, 3],
                                                      pointerScreenID: 9) == [1],
                     "missing pointer screen falls back to the first display")
        suite.expect(WallpaperSupport.systemWallpaperSettingsURL != nil,
                     "System Settings wallpaper deep-link is present")

        let numbers = Array(1...26)
        suite.expect(WallpaperSupport.pageCount(itemCount: 0) == 0,
                     "an empty gallery has no pages")
        suite.expect(WallpaperSupport.pageCount(itemCount: 12) == 1
                        && WallpaperSupport.pageCount(itemCount: 13) == 2
                        && WallpaperSupport.pageCount(itemCount: numbers.count) == 3,
                     "pages contain up to 12 items")
        suite.expect(WallpaperSupport.clampedPage(0, itemCount: numbers.count) == 1
                        && WallpaperSupport.clampedPage(99, itemCount: numbers.count) == 3,
                     "page index stays inside the valid range")
        suite.expect(WallpaperSupport.pageSlice(numbers, page: 1) == Array(1...12)
                        && WallpaperSupport.pageSlice(numbers, page: 2) == Array(13...24)
                        && WallpaperSupport.pageSlice(numbers, page: 3) == [25, 26],
                     "page slices cover the list without overlap")

        let imageURL = URL(fileURLWithPath: "/tmp/vorssaint-wallpaper-test.png")
        suite.expect(WallpaperSupport.imageFileConfigurationData(for: imageURL) != nil
                        && WallpaperSupport.fillScreenOptionValuesData() != nil,
                     "store blobs encode for a still image")
        var root: [String: Any] = [
            "AllSpacesAndDisplays": ["Type": "idle"] as [String: Any],
            "Displays": [
                "DISP-1": ["Type": "individual"] as [String: Any],
            ],
            "Spaces": [
                "SPACE-1": [
                    "Default": ["Type": "individual"] as [String: Any],
                    "Displays": [
                        "DISP-1": ["Type": "individual"] as [String: Any],
                    ],
                ] as [String: Any],
            ],
            "SystemDefault": ["Type": "individual"] as [String: Any],
        ]
        suite.expect(WallpaperSupport.patchStoreRoot(&root, imageURL: imageURL),
                     "store patch rewrites every Desktop slot")
        let allDesktop = (root["AllSpacesAndDisplays"] as? [String: Any])?["Desktop"]
        let displayDesktop = ((root["Displays"] as? [String: Any])?["DISP-1"] as? [String: Any])?["Desktop"]
        let spaceEntry = (root["Spaces"] as? [String: Any])?["SPACE-1"] as? [String: Any]
        let spaceDesktop = ((spaceEntry?["Displays"] as? [String: Any])?["DISP-1"] as? [String: Any])?["Desktop"]
        suite.expect(allDesktop != nil && displayDesktop != nil && spaceDesktop != nil,
                     "AllSpaces, Displays and Spaces Desktop entries are filled")

        // shape System Settings leaves after picking a still (Type linked + image choice)
        let priorConfig = WallpaperSupport.imageFileConfigurationData(
            for: URL(fileURLWithPath: "/tmp/prior-system-settings.png")
        )
        let priorOptions = WallpaperSupport.fillScreenOptionValuesData()
        let priorChoice: [String: Any] = [
            "Provider": "com.apple.wallpaper.choice.image",
            "Files": [] as [Any],
            "Configuration": priorConfig as Any,
        ]
        let priorContent: [String: Any] = [
            "Choices": [priorChoice],
            "Shuffle": "$null",
            "EncodedOptionValues": priorOptions as Any,
        ]
        var linkedRoot: [String: Any] = [
            "AllSpacesAndDisplays": [
                "Type": "linked",
                "Linked": [
                    "LastSet": Date(timeIntervalSince1970: 1),
                    "LastUse": Date(timeIntervalSince1970: 1),
                    "Content": priorContent,
                ] as [String: Any],
            ] as [String: Any],
            "SystemDefault": [
                "Type": "linked",
                "Linked": [
                    "LastSet": Date(timeIntervalSince1970: 1),
                    "LastUse": Date(timeIntervalSince1970: 1),
                    "Content": priorContent,
                ] as [String: Any],
            ] as [String: Any],
            "Displays": [:] as [String: Any],
            "Spaces": [:] as [String: Any],
        ]
        suite.expect(WallpaperSupport.patchStoreRoot(&linkedRoot, imageURL: imageURL),
                     "linked store layout is patched")
        let linkedSlot = (linkedRoot["AllSpacesAndDisplays"] as? [String: Any])?["Linked"] as? [String: Any]
        let linkedDesktop = (linkedRoot["AllSpacesAndDisplays"] as? [String: Any])?["Desktop"]
        let systemLinked = (linkedRoot["SystemDefault"] as? [String: Any])?["Linked"] as? [String: Any]
        let linkedChoicesAny = (linkedSlot?["Content"] as? [String: Any])?["Choices"] as? [Any]
        let linkedFirst = linkedChoicesAny?.first as? [String: Any]
        let linkedProvider = linkedFirst?["Provider"] as? String
        let linkedConfig = linkedFirst?["Configuration"] as? Data
        var linkedRelative: String?
        if let linkedConfig,
           let decoded = try? PropertyListSerialization.propertyList(from: linkedConfig,
                                                                     options: [],
                                                                     format: nil) as? [String: Any],
           let urlDict = decoded["url"] as? [String: Any] {
            linkedRelative = urlDict["relative"] as? String
        }
        suite.expect(linkedSlot?["Content"] != nil && linkedDesktop == nil,
                     "linked layout updates Linked and drops Desktop")
        suite.expect(systemLinked?["Content"] != nil,
                     "SystemDefault linked slot matches System Settings still shape")
        suite.expect(linkedProvider == "com.apple.wallpaper.choice.image"
                        && linkedRelative == imageURL.absoluteString
                        && linkedRelative != URL(fileURLWithPath: "/tmp/prior-system-settings.png").absoluteString,
                     "linked patch replaces the System Settings imageFile choice")

        // stray Linked on an individual container must not steal the Desktop slot
        var individualWithStaleLinked: [String: Any] = [
            "AllSpacesAndDisplays": [
                "Type": "individual",
                "Desktop": ["Type": "keep"] as [String: Any],
                "Linked": [
                    "Content": ["Choices": [] as [Any]] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
            "Displays": [:] as [String: Any],
            "Spaces": [:] as [String: Any],
        ]
        suite.expect(WallpaperSupport.patchStoreRoot(&individualWithStaleLinked, imageURL: imageURL),
                     "individual container with a leftover Linked key still patches")
        let individualAll = individualWithStaleLinked["AllSpacesAndDisplays"] as? [String: Any]
        let patchedDesktop = individualAll?["Desktop"] as? [String: Any]
        let leftoverLinked = individualAll?["Linked"] as? [String: Any]
        let leftoverChoices = (leftoverLinked?["Content"] as? [String: Any])?["Choices"] as? [Any]
        suite.expect(patchedDesktop?["Content"] != nil,
                     "individual Type writes Desktop")
        suite.expect(leftoverChoices?.isEmpty == true,
                     "stray Linked on individual is left alone")

        var missingAllSpaces: [String: Any] = ["Displays": [:] as [String: Any]]
        suite.expect(!WallpaperSupport.patchStoreRoot(&missingAllSpaces, imageURL: imageURL),
                     "store without AllSpacesAndDisplays is rejected")
        var badDisplays: [String: Any] = [
            "AllSpacesAndDisplays": ["Type": "idle"] as [String: Any],
            "Displays": "nope",
        ]
        suite.expect(!WallpaperSupport.patchStoreRoot(&badDisplays, imageURL: imageURL),
                     "store with a non-dict Displays value is rejected")
    }

    private static func checkAppearanceSelection(_ suite: TestSuite, root: URL, darkFolder: URL, png: Data) {
        let darkBookmark = Data([1])
        let lightBookmark = Data([2])
        let configured: [WallpaperAppearance: [Data]] = [.dark: [darkBookmark], .light: [lightBookmark]]
        suite.expect(WallpaperShuffle.Source(appearance: .dark, folderBookmarks: configured, collection: .apple)
                        == .folders(.dark)
                     && WallpaperShuffle.Source(appearance: .light, folderBookmarks: configured, collection: .gallery)
                        == .folders(.light),
                     "the active appearance's folders override the gallery collection")
        suite.expect(WallpaperShuffle.Source(appearance: .light, folderBookmarks: [.dark: [darkBookmark]],
                                             collection: .gallery) == .collection(.gallery)
                     && WallpaperShuffle.Source(appearance: nil, folderBookmarks: configured, collection: .apple)
                        == .collection(.apple),
                     "the collection remains the shuffle source when following is off or this mode has no folders")

        let anotherDarkFolder = root.appendingPathComponent("More dark", isDirectory: true)
        let lightFolder = root.appendingPathComponent("Light", isDirectory: true)
        let preferred = darkFolder.appendingPathComponent("shot.jpg")
        let next = anotherDarkFolder.appendingPathComponent("night.heic")
        let light = lightFolder.appendingPathComponent("light.png")
        for folder in [anotherDarkFolder, lightFolder] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try? png.write(to: next)
        try? png.write(to: light)
        let dark = WallpaperSupport.ownEntries(in: [darkFolder, anotherDarkFolder, light, anotherDarkFolder],
                                               excluding: [], foldersOnly: true) { true }
        let lightEntries = WallpaperSupport.ownEntries(in: [lightFolder], excluding: [], foldersOnly: true) { true }
        let preferredPath = preferred.standardizedFileURL.path
        let nextPath = next.standardizedFileURL.path
        suite.expect(Set(dark.map(\.id)) == [preferredPath, nextPath] && dark.count == 2,
                     "multiple folders supply one mode without extra files or duplicate candidates")
        guard let first = dark.first(where: { $0.id == preferredPath }),
              let second = dark.first(where: { $0.id == nextPath }),
              let lightEntry = lightEntries.first else { return }
        let current = [preferredPath]
        let catalog = WallpaperSupport.catalog(
            apple: [], roots: [.gallery: [darkFolder], .light: [darkFolder, lightFolder], .dark: [anotherDarkFolder]],
            galleryExclusions: []
        ) { true }
        let all = catalog.entries(for: .all)
        suite.expect(Set(all.map(\.id)) == [preferredPath, light.standardizedFileURL.path, nextPath] && all.count == 3
                     && catalog.entries(for: .gallery).map(\.id) == [preferredPath]
                     && Set(catalog.entries(for: .light).map(\.id)) == [preferredPath, light.standardizedFileURL.path]
                     && catalog.entries(for: .dark).map(\.id) == [nextPath],
                     "All includes appearance folders and combines duplicate pictures across collections")
        let withHiddenGalleryPicture = WallpaperSupport.catalog(
            apple: [], roots: [.gallery: [darkFolder], .light: [darkFolder]], galleryExclusions: [preferredPath]
        ) { true }
        suite.expect(withHiddenGalleryPicture.entries(for: .gallery).isEmpty
                     && withHiddenGalleryPicture.entries(for: .light).map(\.id) == [preferredPath],
                     "hiding a Gallery picture does not remove its Light assignment")
        suite.expect(WallpaperShuffle.select(in: dark, currentPaths: current, scheduled: true, shuffle: true)
                        == .apply(second),
                     "the timer shuffles within the active appearance and skips the picture already shown")
        suite.expect(WallpaperShuffle.select(in: [second, first], currentPaths: current,
                                             scheduled: false, shuffle: true) == .keepCurrent,
                     "an appearance change preserves a shared file already on every display")
        suite.expect(WallpaperShuffle.select(in: [second, first], currentPaths: [light.path],
                                             scheduled: false, shuffle: false) == .apply(second),
                     "an appearance change applies the first available wallpaper even when shuffle is off")
        suite.expect(WallpaperShuffle.select(in: [second, first], currentPaths: [nextPath],
                                             scheduled: false, shuffle: true, rememberedPath: preferredPath) == .apply(first),
                     "an appearance change restores the remembered wallpaper even when the current one is in both modes")
        suite.expect(WallpaperShuffle.select(in: dark, currentPaths: [preferredPath],
                                             scheduled: true, shuffle: true, rememberedPath: preferredPath) == .apply(second),
                     "remembering a wallpaper does not pin it during timed shuffle")
        suite.expect(WallpaperShuffle.select(in: [second], currentPaths: [light.path],
                                             scheduled: false, shuffle: false, rememberedPath: preferredPath) == .apply(second),
                     "a missing remembered wallpaper falls back to an available wallpaper")
        suite.expect(WallpaperShuffle.select(in: lightEntries, currentPaths: current,
                                             scheduled: false, shuffle: true) == .apply(lightEntry),
                     "switching to light mode immediately selects a light picture")
        suite.expect(WallpaperShuffle.select(in: [first], currentPaths: current,
                                             scheduled: true, shuffle: true) == .keepCurrent
                     && WallpaperShuffle.select(in: [], currentPaths: current, scheduled: false, shuffle: false)
                        == .unavailable,
                     "a single current image stays in place and an empty configured folder has no fallback")
    }

    private static func checkFolderAssignments(_ suite: TestSuite, folder: URL) {
        typealias Source = WallpaperFolderAssignment.Source
        let galleryBookmark = Data([10])
        let darkBookmark = Data([20])
        let unresolvedBookmark = Data([30])
        let gallerySource = Source(bookmark: galleryBookmark, url: folder, isReachable: true)
        let darkSource = Source(bookmark: darkBookmark, url: folder, isReachable: true)
        let unavailable = Source(bookmark: unresolvedBookmark, url: nil, isReachable: false)
        let rows = WallpaperFolderAssignment.grouped([
            .gallery: [gallerySource], .light: [unavailable], .dark: [darkSource, unavailable]
        ])
        suite.expect(rows.count == 2, "one folder row joins assignments from different bookmarks to the same folder")
        guard let row = rows.first, let missing = rows.last, rows.count == 2 else { return }
        suite.expect(row.includes(.gallery) && !row.includes(.light) && row.includes(.dark)
                     && row.updating([], for: .light, included: true) == [galleryBookmark]
                     && row.updating([darkBookmark, unresolvedBookmark], for: .dark, included: false)
                        == [unresolvedBookmark],
                     "changing an assignment reuses the saved bookmark and only changes the selected collection")
        suite.expect(!missing.isReachable && missing.includes(.light) && missing.includes(.dark),
                     "a missing folder remains manageable in one row using its bookmark")
        let unassigned = WallpaperFolderAssignment.grouped([:], retained: [gallerySource])
        suite.expect(unassigned.count == 1 && unassigned.first?.isAssigned == false
                     && unassigned.first?.updating([], for: .dark, included: true) == [galleryBookmark],
                     "a retained folder appears without assignments and can be assigned again")
        let earlier = Source(bookmark: Data([40]),
                             url: folder.deletingLastPathComponent().appendingPathComponent("Earlier"),
                             isReachable: true)
        let beforeAssignment = WallpaperFolderAssignment.grouped([.gallery: [gallerySource], .dark: [earlier]])
        let afterAssignment = WallpaperFolderAssignment.grouped([.gallery: [earlier, gallerySource], .dark: [earlier]])
        suite.expect(beforeAssignment.map(\.id) == afterAssignment.map(\.id),
                     "assigning a folder to Gallery keeps the folder table in the same order")

        var selection = WallpaperSupport.CollectionSelection(savedCollection: "own", savedAppearance: nil)
        suite.expect(selection.selected == .gallery
                     && WallpaperSupport.Filter.allCases.map(FeatureStrings.wallpaper(.enUS).collectionTitle)
                        == ["All", "Gallery", "Light", "Dark", "Apple"],
                     "the old Yours preference loads as Gallery and the five tabs use the agreed order")
        selection.select(.dark)
        suite.expect(selection.selected == .dark && selection.fallback == .gallery
                     && WallpaperSupport.CollectionSelection(savedCollection: "own", savedAppearance: "dark")
                        .selected == .dark,
                     "appearance browsing persists separately and keeps the selected standard shuffle collection")
    }

    private static func checkApplyOrdering(_ suite: TestSuite) {
        var finished = false
        let check = Task { @MainActor in
            var queue = WallpaperApplyQueue()
            var finishWrite: CheckedContinuation<Void, Never>?
            var applied: [String] = []
            let shuffle = queue.enqueue {
                await withCheckedContinuation { finishWrite = $0 }
                applied.append("shuffle")
            }
            while finishWrite == nil, !Task.isCancelled { await Task.yield() }
            guard let finishWrite else { return }
            shuffle.cancel()
            let manual = queue.enqueue { applied.append("manual") }
            try? await Task.sleep(for: .milliseconds(20))
            suite.expect(applied.isEmpty, "a new wallpaper waits for a cancelled write to finish")
            finishWrite.resume()
            await manual.value
            suite.expect(applied == ["shuffle", "manual"], "the newer wallpaper choice is applied last")
            finished = true
        }
        let deadline = Date().addingTimeInterval(5)
        while !finished && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        if !finished { check.cancel() }
        suite.expect(finished, "wallpaper apply ordering completes")
    }
}

/// Add image and Add folder, compiled from the service against these doubles.
/// The island never activates the app, and an inactive app's picker opens
/// behind the active app's window, so every picker has to come forward.
enum WallpaperPickerContract {
    static var steps: [String] = []

    final class Window {
        struct Level { let rawValue: Int }
        var level = Level(rawValue: 26)
    }
    final class Application {
        func activate(ignoringOtherApps: Bool) { WallpaperPickerContract.steps.append("activate") }
    }
    final class Panel {
        static var latest: Panel?
        var canChooseFiles = true
        var canChooseDirectories = false
        var allowsMultipleSelection = false
        var allowedContentTypes: [UTType] = []
        var message = ""
        var level = Window.Level(rawValue: 0)
        var urls: [URL] = []
        var completion: ((NSApplication.ModalResponse) -> Void)?
        init() { Self.latest = self }
        func begin(completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
            WallpaperPickerContract.steps.append("begin")
            completion = completionHandler
        }
        func makeKeyAndOrderFront(_ sender: Any?) { WallpaperPickerContract.steps.append("front") }
        func finish(_ response: NSApplication.ModalResponse) {
            let callback = completion
            completion = nil
            callback?(response)
        }
    }
    final class Island {
        static let shared = Island()
        var presentationWindow: Window?
    }
    final class Interaction {
        static let shared = Interaction()
        var isPresentingPopoverModal = false
    }
    class Fixture {
        typealias NSOpenPanel = Panel
        typealias NSWindow = Window
        typealias NotchService = Island
        typealias PanelInteractionState = Interaction
        var NSApp = Application()
        var isAvailable = true
        var openPanel: Panel?
        var remembered: [[URL]] = []
        var pickedFoldersByRole: [WallpaperFolderRole: [URL]] = [:]
        func remember(urls: [URL]) { remembered.append(urls) }
        func rememberFolders(_ urls: [URL], for role: WallpaperFolderRole) {
            pickedFoldersByRole[role] = urls
        }
    }

    static func run(_ suite: TestSuite) {
        defer {
            steps = []
            Panel.latest = nil
            Island.shared.presentationWindow = nil
            Interaction.shared.isPresentingPopoverModal = false
        }
        let picked = [URL(fileURLWithPath: "/tmp/one.png"), URL(fileURLWithPath: "/tmp/two.heic")]
        for inNotch in [false, true] {
            let host = inNotch ? "island" : "menu panel"
            let island = Window()
            Island.shared.presentationWindow = island
            let service = Service()
            steps = []
            Panel.latest = nil
            service.addImages(inNotch: inNotch)
            guard let images = Panel.latest else {
                suite.expect(false, "Add image opens a picker from the \(host)")
                continue
            }
            suite.expect(steps == ["begin", "activate", "front"],
                         "a picker from the \(host) activates the app and comes to the front")
            suite.expect(inNotch ? images.level.rawValue > island.level.rawValue : images.level.rawValue == 0,
                         inNotch ? "the island's picker opens above the island" : "the menu panel's picker keeps its level")
            suite.expect(images.canChooseFiles && !images.canChooseDirectories && images.allowsMultipleSelection
                            && Interaction.shared.isPresentingPopoverModal == !inNotch,
                         "Add image picks several images and holds only the menu panel open")
            steps = []
            service.addFolder(inNotch: inNotch)
            suite.expect(Panel.latest === images && steps == ["activate", "front"],
                         "a click while the \(host)'s picker is up brings it forward instead of doing nothing")
            images.urls = picked
            images.finish(.OK)
            suite.expect(service.remembered == [picked] && service.openPanel == nil
                            && !Interaction.shared.isPresentingPopoverModal,
                         "choosing images keeps them and frees the buttons")
            steps = []
            service.addFolder(inNotch: inNotch)
            guard let folders = Panel.latest, folders !== images else {
                suite.expect(false, "Add folder opens its own picker once the first one closed")
                continue
            }
            suite.expect(!folders.canChooseFiles && folders.canChooseDirectories && folders.allowsMultipleSelection
                            && steps == ["begin", "activate", "front"],
                         "Add Folders opens a multi-folder picker in front")
            folders.finish(.cancel)
            suite.expect(service.remembered == [picked] && service.openPanel == nil
                            && !Interaction.shared.isPresentingPopoverModal,
                         "cancelling keeps nothing and frees the buttons")

            service.addFolder(inNotch: inNotch, for: .dark)
            let appearancePicker = Panel.latest
            suite.expect(appearancePicker?.canChooseFiles == false
                            && appearancePicker?.canChooseDirectories == true
                            && appearancePicker?.allowsMultipleSelection == true,
                         "the dark mode picker accepts multiple folders from the \(host)")
            let pickedFolders = [URL(fileURLWithPath: "/tmp/first", isDirectory: true),
                                 URL(fileURLWithPath: "/tmp/second", isDirectory: true)]
            appearancePicker?.urls = pickedFolders
            appearancePicker?.finish(.OK)
            suite.expect(service.pickedFoldersByRole == [.dark: pickedFolders] && service.remembered == [picked]
                            && service.openPanel == nil && !Interaction.shared.isPresentingPopoverModal,
                         "mode folders stay in their chosen appearance and out of the global collection")
        }
        let lone = Service()
        Island.shared.presentationWindow = nil
        steps = []
        Panel.latest = nil
        lone.addImages(inNotch: true)
        suite.expect(Panel.latest?.level.rawValue == 0 && steps == ["begin", "activate", "front"],
                     "without an island window the picker still comes forward at its own level")
        Panel.latest?.finish(.cancel)

        let crossing = Service()
        let crossingIsland = Window()
        Island.shared.presentationWindow = crossingIsland
        Panel.latest = nil
        crossing.addImages(inNotch: false)
        let fromMenuPanel = Panel.latest
        steps = []
        crossing.addFolder(inNotch: true)
        suite.expect(fromMenuPanel != nil && Panel.latest === fromMenuPanel && steps == ["activate", "front"]
                        && (fromMenuPanel?.level.rawValue ?? 0) > crossingIsland.level.rawValue,
                     "a click from the island raises the menu panel's picker above the island")
        fromMenuPanel?.finish(.cancel)
        suite.expect(crossing.openPanel == nil && !Interaction.shared.isPresentingPopoverModal,
                     "closing that picker frees the buttons and the menu panel")

        let unavailable = Service()
        unavailable.isAvailable = false
        steps = []
        Panel.latest = nil
        unavailable.addImages(inNotch: false)
        unavailable.addFolder(inNotch: true)
        suite.expect(Panel.latest == nil && steps.isEmpty, "the feature turned off opens no picker")
    }
}
