// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers

/// Apple stills + bookmarked own images. Apply-all hits WallpaperAgent's store.
final class WallpaperService: ObservableObject {
    static let shared = WallpaperService()

    struct OwnSource: Identifiable, Equatable {
        let id: String
        let title: String
        let isFolder: Bool
        let isReachable: Bool
        let bookmark: Data
    }

    @Published private(set) var entries: [WallpaperSupport.Entry] = []
    @Published private(set) var ownSources: [OwnSource] = []
    @Published private(set) var filter: WallpaperSupport.Filter = .all
    @Published private(set) var lastError: String?
    @Published private(set) var appliedPath: String?
    @Published private(set) var isLoading = false
    // true while materializing an iCloud still or finishing apply
    @Published private(set) var isApplying = false
    @Published private(set) var isDownloading = false
    @Published private(set) var shuffleEnabled: Bool
    @Published private(set) var shuffleMinutes: Int
    // bumps when thumb generation changes so cell .task restarts
    @Published private(set) var thumbEpoch = 0

    private var ownBookmarks: [Data] = []
    // folder-child paths the user hid from the gallery (files stay on disk)
    private var excludedOwnPaths: Set<String> = []
    // file bookmark path → Data (built in rebuildOwnSources; gallery X match without FS)
    private var fileBookmarkByPath: [String: Data] = [:]
    private var pathByFileBookmark: [Data: String] = [:]
    private var scopedURLs: [URL] = []
    private var openPanel: NSOpenPanel?
    // Apple catalog barely changes; keep after first scan to avoid tab hitch
    private var cachedApple: [WallpaperSupport.Entry]?
    private let galleryLifecycle = WallpaperGalleryLifecycle()
    private var shuffleTask: Task<Void, Never>?
    private var applyQueue = WallpaperApplyQueue()
    private var isApplyingShuffle = false
    private var applyToken = UUID()
    // lock-backed copy so detached apply-all can bail if a newer apply won
    private let applyGenerationLock = NSLock()
    private var applyGeneration = UUID()

    private init() {
        let defaults = UserDefaults.standard
        shuffleEnabled = defaults.bool(forKey: DefaultsKey.wallpaperShuffleEnabled)
        shuffleMinutes = WallpaperShuffle.validatedMinutes(
            defaults.integer(forKey: DefaultsKey.wallpaperShuffleMinutes)
        )
        loadBookmarks()
        loadExclusions()
        loadFilter()
    }

    var isAvailable: Bool { AppFeature.wallpaper.isAvailable }

    var ownFolderSources: [OwnSource] {
        ownSources.filter(\.isFolder)
    }

    // folders + unreachable + file bookmarks with no gallery cell (after catalog is ready)
    var removableChipSources: [OwnSource] {
        // while scanning, every file bookmark would look like an orphan
        if isLoading {
            return ownSources.filter { $0.isFolder || !$0.isReachable }
        }
        let ownIDs = Set(entries.lazy.filter { $0.source == .own }.map(\.id))
        return ownSources.filter { source in
            if source.isFolder || !source.isReachable { return true }
            guard let path = pathByFileBookmark[source.bookmark] else { return true }
            return !ownIDs.contains(path)
        }
    }

    var visibleEntries: [WallpaperSupport.Entry] {
        WallpaperSupport.filtered(entries, by: filter)
    }

    var applyAllDisplays: Bool {
        get {
            if UserDefaults.standard.object(forKey: DefaultsKey.wallpaperApplyAllDisplays) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: DefaultsKey.wallpaperApplyAllDisplays)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: DefaultsKey.wallpaperApplyAllDisplays)
            objectWillChange.send()
        }
    }

    func syncWithPreferences() {
        if !isAvailable {
            galleryLifecycle.endAll()
            shuffleTask?.cancel()
            shuffleTask = nil
            cancelApply()
            stopAccessing()
            cachedApple = nil
            bumpThumbGeneration()
            WallpaperThumbnailCache.clear()
            // keep bookmarks (settings intact on reinstall); clear live catalog only
            ownSources = []
            entries = []
            lastError = nil
            appliedPath = nil
            isLoading = false
            WallpaperStore.removeBackup()
            return
        }
        WallpaperStore.migrateLegacyBackupIfNeeded()
        if shuffleTask == nil { restartShuffleTimer() }
        if galleryLifecycle.isVisible { refresh(forceAppleRescan: false) }
    }

    func suspend() {
        stopAccessing()
    }

    func setFilter(_ filter: WallpaperSupport.Filter) {
        self.filter = filter
        UserDefaults.standard.set(filter.rawValue, forKey: DefaultsKey.wallpaperFilter)
    }

    func setShuffleEnabled(_ enabled: Bool) {
        guard isAvailable, shuffleEnabled != enabled else { return }
        shuffleEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: DefaultsKey.wallpaperShuffleEnabled)
        if !enabled, isApplyingShuffle { cancelApply() }
        restartShuffleTimer()
    }

    func setShuffleMinutes(_ minutes: Int) {
        guard isAvailable, WallpaperShuffle.validMinutes.contains(minutes), shuffleMinutes != minutes
        else { return }
        shuffleMinutes = minutes
        UserDefaults.standard.set(minutes, forKey: DefaultsKey.wallpaperShuffleMinutes)
        restartShuffleTimer()
    }

    private func restartShuffleTimer(after applying: Task<Void, Never>? = nil) {
        shuffleTask?.cancel()
        shuffleTask = nil
        guard isAvailable, shuffleEnabled else { return }
        let interval = Duration.seconds(shuffleMinutes * 60)
        shuffleTask = Task { @MainActor [weak self] in
            await applying?.value
            await WallpaperShuffle.run(every: interval) { [weak self] in
                await self?.shuffleWallpaper()
            }
        }
    }

    @MainActor
    private func shuffleWallpaper() async {
        guard isAvailable, shuffleEnabled, !isApplying, !Task.isCancelled else { return }
        // Scheduled changes cover the visible Space on every display. The
        // existing toggle also applies the image to the remaining Spaces.
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let currentPaths = Set(screens.compactMap {
            NSWorkspace.shared.desktopImageURL(for: $0)?.standardizedFileURL.path
        })
        let selection = filter
        let bookmarks = ownBookmarks
        let exclusions = excludedOwnPaths
        let roots = selection == .apple ? [] : resolveOwnBookmarks().map(\.url)
        let scopedRoots = roots.filter { $0.startAccessingSecurityScopedResource() }
        defer { scopedRoots.forEach { $0.stopAccessingSecurityScopedResource() } }

        // Use the same catalog rules as the gallery without opening a viewer or
        // starting thumbnail work. Resolve folders again to pick up disk changes.
        let appleCache = cachedApple
        let scan = Task.detached(priority: .utility) {
            let apple = appleCache ?? WallpaperSupport.enumerateAppleEntries()
            let own = WallpaperSupport.ownEntries(in: roots, excluding: exclusions) { !Task.isCancelled }
            let usable = WallpaperSupport.merge(apple: apple, own: own).filter {
                !Task.isCancelled && Self.canShuffle($0.imageURL)
            }
            let candidates = WallpaperShuffle.candidates(in: usable, filter: selection, currentPaths: currentPaths)
            let entry = WallpaperShuffle.firstDecodableCandidate(in: candidates.shuffled())
            return (apple, entry)
        }
        let (apple, entry) = await withTaskCancellationHandler {
            await scan.value
        } onCancel: {
            scan.cancel()
        }
        guard !Task.isCancelled, isAvailable, shuffleEnabled, !isApplying, selection == filter,
              selection == .apple || (bookmarks == ownBookmarks && exclusions == excludedOwnPaths)
        else { return }
        if cachedApple == nil { cachedApple = apple }

        guard let entry else { return }
        await apply(entry, on: NSScreen.screens, isShuffle: true)?.value
    }

    func prefetchNearbyPages(for filter: WallpaperSupport.Filter, around page: Int) {
        let visible = WallpaperSupport.filtered(entries, by: filter)
        let current = WallpaperSupport.pageSlice(visible, page: page)
        let next = WallpaperSupport.pageSlice(visible, page: page + 1)
        WallpaperThumbnailCache.prefetch(current.map(\.previewURL) + next.map(\.previewURL))
    }

    // bump decode generation then prefetch the new page (cancels older cell/prefetch work)
    func preparePageThumbs(for filter: WallpaperSupport.Filter, around page: Int) {
        bumpThumbGeneration()
        prefetchNearbyPages(for: filter, around: page)
    }

    func beginViewing(_ viewer: UUID) {
        galleryLifecycle.begin(viewer)
        if !isApplying, let screen = NSScreen.withMouse ?? NSScreen.screens.first {
            appliedPath = NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL.path
        }
        refresh(forceAppleRescan: false)
    }

    func endViewing(_ viewer: UUID) {
        guard galleryLifecycle.end(viewer) else { return }
        isLoading = false
        bumpThumbGeneration()
    }

    private func bumpThumbGeneration() {
        WallpaperThumbnailCache.beginGeneration()
        thumbEpoch &+= 1
    }

    // scan off-main; publish catalog first, thumbs later
    func refresh(forceAppleRescan: Bool = false) {
        guard isAvailable else {
            entries = []
            isLoading = false
            return
        }
        guard galleryLifecycle.isVisible else { return }
        // one resolve pass — startAccessing / own roots / sources share it
        let resolved = resolveOwnBookmarks()
        startAccessing(resolved)
        rebuildOwnSources(from: resolved)
        let roots = resolved.map(\.url)
        let excluded = excludedOwnPaths
        let appleCache = forceAppleRescan ? nil : cachedApple
        let token = galleryLifecycle.invalidate()
        bumpThumbGeneration()
        if entries.isEmpty {
            isLoading = true
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let apple = appleCache ?? WallpaperSupport.enumerateAppleEntries()
            guard self?.galleryLifecycle.accepts(token) == true else { return }

            let own = WallpaperSupport.ownEntries(in: roots, excluding: excluded) {
                self?.galleryLifecycle.accepts(token) == true
            }
            guard self?.galleryLifecycle.accepts(token) == true else { return }

            let merged = WallpaperSupport.merge(apple: apple, own: own)
            DispatchQueue.main.async {
                guard let self, self.galleryLifecycle.accepts(token) else { return }
                if appleCache == nil {
                    self.cachedApple = apple
                }
                self.entries = merged
                self.isLoading = false
                self.prefetchNearbyPages(for: self.filter, around: 1)
            }
        }
    }

    @MainActor
    func apply(_ entry: WallpaperSupport.Entry) {
        guard isAvailable else { return }
        if let applying = apply(entry, on: targetScreens(), isShuffle: false) {
            restartShuffleTimer(after: applying)
        }
    }

    private func cancelApply() {
        let cancelled = UUID()
        applyToken = cancelled
        setApplyGeneration(cancelled)
        isApplying = false
        isApplyingShuffle = false
        isDownloading = false
    }

    @MainActor
    private func apply(_ entry: WallpaperSupport.Entry, on chosen: [NSScreen],
                       isShuffle: Bool) -> Task<Void, Never>? {
        lastError = nil
        let url = entry.imageURL.standardizedFileURL
        guard !chosen.isEmpty else {
            lastError = FeatureStrings.wallpaper(L10n.shared.language).applyFailed
            return nil
        }

        let token = UUID()
        applyToken = token
        setApplyGeneration(token)
        let applyAll = applyAllDisplays
        isApplying = true
        isApplyingShuffle = isShuffle
        return applyQueue.enqueue { [weak self] in
            guard let self, self.isAvailable, self.applyToken == token else { return }
            defer {
                if self.applyToken == token {
                    self.isApplying = false
                    self.isApplyingShuffle = false
                    self.isDownloading = false
                }
            }

            if isShuffle {
                guard Self.canShuffle(url) else { return }
            } else if !(await self.ensureLocalFile(url, token: token)) {
                guard self.isAvailable, self.applyToken == token else { return }
                self.lastError = FeatureStrings.wallpaper(L10n.shared.language).downloadFailed
                return
            }
            guard self.isAvailable, self.applyToken == token else { return }

            let currentOK = await self.setDesktopImage(url, on: chosen, token: token,
                                                       refreshSameImage: !isShuffle)
            guard self.isAvailable, self.applyToken == token else { return }

            // For shuffle, AppKit must accept the image on the visible Spaces
            // before it can be persisted for the other Spaces.
            if applyAll && (!isShuffle || currentOK) {
                // plist + killall off main; bail if a newer apply superseded us
                let expected = token
                let allOK = await Task.detached(priority: .userInitiated) { [weak self] in
                    guard let self else { return false }
                    return WallpaperStore.setImageOnAllSpaces(url) {
                        self.currentApplyGeneration() == expected
                    }
                }.value
                guard self.isAvailable, self.applyToken == token else { return }
                if allOK || currentOK {
                    self.appliedPath = url.path
                }
                // store patch miss keeps current-space apply; do not banner as failure
                if !allOK && !currentOK {
                    self.lastError = FeatureStrings.wallpaper(L10n.shared.language).applyFailed
                }
                return
            }

            if currentOK {
                self.appliedPath = url.path
            } else {
                self.lastError = FeatureStrings.wallpaper(L10n.shared.language).applyFailed
            }
        }
    }

    private static func canShuffle(_ url: URL) -> Bool {
        FileManager.default.isReadableFile(atPath: url.path) && !needsCloudDownload(url)
    }

    // iCloud Drive placeholder — pull the bytes before NSWorkspace / store write
    static func needsCloudDownload(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              values.isUbiquitousItem == true
        else { return false }
        return values.ubiquitousItemDownloadingStatus != .current
    }

    @MainActor
    private func ensureLocalFile(_ url: URL, token: UUID) async -> Bool {
        guard Self.needsCloudDownload(url) else { return true }
        isDownloading = true
        do {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
        } catch {
            return false
        }
        let deadline = ContinuousClock.now + .seconds(60)
        while ContinuousClock.now < deadline {
            guard isAvailable, applyToken == token else { return false }
            if (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingErrorKey])
                .ubiquitousItemDownloadingError) != nil {
                return false
            }
            if !Self.needsCloudDownload(url) { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return !Self.needsCloudDownload(url)
    }

    private func setApplyGeneration(_ token: UUID) {
        applyGenerationLock.lock()
        applyGeneration = token
        applyGenerationLock.unlock()
    }

    private func currentApplyGeneration() -> UUID {
        applyGenerationLock.lock()
        defer { applyGenerationLock.unlock() }
        return applyGeneration
    }

    private func targetScreens() -> [NSScreen] {
        if applyAllDisplays {
            return NSScreen.screens
        }
        if let screen = NSScreen.withMouse {
            return [screen]
        }
        return NSScreen.screens.first.map { [$0] } ?? []
    }

    // fill crop; clear same-URL first (macOS skips refresh otherwise).
    // MainActor so NSWorkspace + applyToken/isAvailable stay on one thread; sleep still yields.
    @MainActor
    private func setDesktopImage(_ url: URL, on screens: [NSScreen], token: UUID,
                                 refreshSameImage: Bool) async -> Bool {
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: true,
        ]
        var needsPause = false
        for screen in screens where refreshSameImage {
            if NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL == url {
                do {
                    try NSWorkspace.shared.setDesktopImageURL(
                        URL(fileURLWithPath: ""), for: screen, options: [:])
                    needsPause = true
                } catch {
                    // still try the set below
                }
            }
        }
        if needsPause {
            try? await Task.sleep(for: .milliseconds(400))
            guard isAvailable, applyToken == token else { return false }
        }
        var ok = true
        for screen in screens {
            if !refreshSameImage, NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL == url {
                continue
            }
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
            } catch {
                ok = false
            }
        }
        return ok
    }

    func addImages(inNotch: Bool) {
        guard isAvailable else { return }
        // a picker already up, maybe behind another window, comes forward again
        if let openPanel { bringForward(openPanel, inNotch: inNotch); return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        // match gallery extensions so a pick always gets a cell
        let types = WallpaperSupport.imageExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = types.isEmpty ? [.image] : types
        panel.message = FeatureStrings.wallpaper(L10n.shared.language).addImagePrompt
        present(panel, inNotch: inNotch) { [weak self] urls in
            self?.remember(urls: urls)
        }
    }

    func addFolder(inNotch: Bool) {
        guard isAvailable else { return }
        if let openPanel { bringForward(openPanel, inNotch: inNotch); return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = FeatureStrings.wallpaper(L10n.shared.language).addFolderPrompt
        present(panel, inNotch: inNotch) { [weak self] urls in
            self?.remember(urls: urls)
        }
    }

    // keeps the island open while a picker is up, like its other choosers
    var isChoosingSource: Bool { openPanel != nil }

    func openSystemWallpaperSettings() {
        guard let url = WallpaperSupport.systemWallpaperSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Bookmarks

    private func present(_ panel: NSOpenPanel, inNotch: Bool, completion: @escaping ([URL]) -> Void) {
        openPanel = panel
        // keep the menu panel up only while its picker is on screen; the
        // island stays open through isChoosingSource
        if !inNotch { PanelInteractionState.shared.isPresentingPopoverModal = true }
        panel.begin { [weak self] response in
            if !inNotch { PanelInteractionState.shared.isPresentingPopoverModal = false }
            guard let self else { return }
            self.openPanel = nil
            guard response == .OK else { return }
            completion(panel.urls)
        }
        bringForward(panel, inNotch: inNotch)
    }

    // an inactive app's picker opens behind the front app's window, and the
    // island never activates the app, so the buttons seemed to do nothing
    private func bringForward(_ panel: NSOpenPanel, inNotch: Bool) {
        // the island floats above ordinary windows; stand just above it there
        if inNotch, let island = NotchService.shared.presentationWindow {
            panel.level = NSWindow.Level(rawValue: island.level.rawValue + 1)
        }
        NSApp.activate(ignoringOtherApps: true)
        // activation alone can leave the nonactivating island holding focus
        panel.makeKeyAndOrderFront(nil)
    }

    private func remember(urls: [URL]) {
        for url in urls {
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            if exists && !isDir.boolValue && !WallpaperSupport.isStillImageURL(url) {
                continue
            }
            guard let data = try? url.bookmarkData(options: .withSecurityScope,
                                                   includingResourceValuesForKeys: nil,
                                                   relativeTo: nil)
            else { continue }
            let path = url.standardizedFileURL.path
            // drop older bookmarks that resolve to the same path (Data blobs differ)
            ownBookmarks.removeAll { existing in
                resolveBookmark(existing)?.standardizedFileURL.path == path
            }
            ownBookmarks.append(data)
            // re-adding clears a prior hide of this path (and children if folder)
            excludedOwnPaths.remove(path)
            if exists && isDir.boolValue {
                excludedOwnPaths = excludedOwnPaths.filter { !$0.hasPrefix(path + "/") }
            }
        }
        persistBookmarks()
        persistExclusions()
        rebuildOwnSources()
        refresh(forceAppleRescan: false)
    }

    func removeOwnSource(_ source: OwnSource) {
        guard isAvailable else { return }
        removeOwnBookmark(source.bookmark, knownFolder: source.isFolder)
    }

    // gallery X: drop a file bookmark, or hide one image under a folder bookmark
    func removeOwnEntry(_ entry: WallpaperSupport.Entry) {
        guard isAvailable, entry.source == .own else { return }
        let path = entry.id
        if let data = fileBookmarkByPath[path] {
            removeOwnBookmark(data, knownFolder: false)
            return
        }
        excludedOwnPaths.insert(path)
        persistExclusions()
        // drop in-flight scan so it cannot republish this path
        galleryLifecycle.invalidate()
        entries.removeAll { $0.id == path }
    }

    private func removeOwnBookmark(_ data: Data, knownFolder: Bool?) {
        if let url = resolveBookmark(data) {
            let path = url.standardizedFileURL.path
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            let isFolder = knownFolder ?? (exists ? isDir.boolValue : url.hasDirectoryPath)
            if isFolder {
                excludedOwnPaths = excludedOwnPaths.filter { !$0.hasPrefix(path + "/") }
            } else {
                excludedOwnPaths.remove(path)
            }
            persistExclusions()
        }
        ownBookmarks.removeAll { $0 == data }
        persistBookmarks()
        rebuildOwnSources()
        refresh(forceAppleRescan: false)
    }

    private func loadBookmarks() {
        ownBookmarks = UserDefaults.standard.array(forKey: DefaultsKey.wallpaperOwnBookmarks) as? [Data]
            ?? []
    }

    private func persistBookmarks() {
        UserDefaults.standard.set(ownBookmarks, forKey: DefaultsKey.wallpaperOwnBookmarks)
    }

    private func loadExclusions() {
        let list = UserDefaults.standard.array(forKey: DefaultsKey.wallpaperExcludedOwnPaths) as? [String]
            ?? []
        excludedOwnPaths = Set(list)
    }

    private func persistExclusions() {
        UserDefaults.standard.set(Array(excludedOwnPaths).sorted(),
                                  forKey: DefaultsKey.wallpaperExcludedOwnPaths)
    }

    private func rebuildOwnSources(from resolved: [ResolvedBookmark]? = nil) {
        let unavailable = FeatureStrings.wallpaper(L10n.shared.language).sourceUnavailable
        var byData: [Data: URL] = [:]
        if let resolved {
            for item in resolved {
                byData[item.data] = item.url
            }
        }
        var fileMap: [String: Data] = [:]
        var pathMap: [Data: String] = [:]
        ownSources = ownBookmarks.enumerated().map { index, data in
            let id = bookmarkIdentity(data, index: index)
            let url = byData[data] ?? resolveBookmark(data)
            if let url {
                var isDir: ObjCBool = false
                let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
                let isFolder = exists ? isDir.boolValue : url.hasDirectoryPath
                if exists && !isDir.boolValue {
                    let path = url.standardizedFileURL.path
                    fileMap[path] = data
                    pathMap[data] = path
                }
                return OwnSource(id: id,
                                 title: url.lastPathComponent,
                                 isFolder: isFolder,
                                 isReachable: exists,
                                 bookmark: data)
            }
            // resolve failed (unmounted volume, stale bookmark) — still list so user can remove
            return OwnSource(id: id,
                             title: unavailable,
                             isFolder: false,
                             isReachable: false,
                             bookmark: data)
        }
        fileBookmarkByPath = fileMap
        pathByFileBookmark = pathMap
    }

    // stable ForEach id from bookmark bytes (index is fallback salt only)
    private func bookmarkIdentity(_ data: Data, index: Int) -> String {
        var hasher = Hasher()
        hasher.combine(data)
        return "bm-\(hasher.finalize())-\(index)"
    }

    private func loadFilter() {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.wallpaperFilter) ?? ""
        filter = WallpaperSupport.Filter(rawValue: raw) ?? .all
    }

    private func stopAccessing() {
        for url in scopedURLs {
            url.stopAccessingSecurityScopedResource()
        }
        scopedURLs.removeAll()
    }

    private func startAccessing(_ resolved: [ResolvedBookmark]? = nil) {
        stopAccessing()
        let items = resolved ?? resolveOwnBookmarks()
        for item in items {
            if item.url.startAccessingSecurityScopedResource() {
                scopedURLs.append(item.url)
            }
        }
    }

    private struct ResolvedBookmark {
        let data: Data
        let url: URL
    }

    // resolve once per pass; withoutMounting so a missing network volume cannot stall
    private func resolveOwnBookmarks() -> [ResolvedBookmark] {
        var result: [ResolvedBookmark] = []
        var seen = Set<String>()
        for data in ownBookmarks {
            guard let url = resolveBookmark(data) else { continue }
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            result.append(ResolvedBookmark(data: data, url: url))
        }
        return result
    }

    private func resolveBookmark(_ data: Data) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: data,
                        options: [.withSecurityScope, .withoutUI, .withoutMounting],
                        relativeTo: nil,
                        bookmarkDataIsStale: &stale)
    }
}

// panel thumbs; process lifetime, cleared on uninstall
enum WallpaperThumbnailCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 400
        return cache
    }()

    private static let lock = NSLock()
    private static var generation = UUID()

    private static let prefetchQueue = DispatchQueue(
        label: "com.vorssaint.utils.wallpaper-thumbs",
        qos: .utility,
        attributes: .concurrent
    )

    static func image(for url: URL, maxPixel: Int = 160) -> NSImage? {
        cache.object(forKey: key(url, maxPixel))
    }

    static func store(_ image: NSImage, for url: URL, maxPixel: Int = 160) {
        cache.setObject(image, forKey: key(url, maxPixel))
    }

    static func clear() {
        cache.removeAllObjects()
    }

    // bump so in-flight scan/decode loops bail out
    static func beginGeneration() {
        lock.lock()
        generation = UUID()
        lock.unlock()
    }

    static func cancelPending() {
        beginGeneration()
    }

    static func snapshotGeneration() -> UUID {
        currentGeneration
    }

    static func matchesGeneration(_ generation: UUID) -> Bool {
        currentGeneration == generation
    }

    private static var currentGeneration: UUID {
        lock.lock()
        defer { lock.unlock() }
        return generation
    }

    static func prefetch(_ urls: [URL], maxPixel: Int = 160) {
        guard !urls.isEmpty else { return }
        let gen = currentGeneration
        prefetchQueue.async {
            prefetchSync(urls, maxPixel: maxPixel, generation: gen)
        }
    }

    // call from a background queue only
    static func prefetchSync(_ urls: [URL], maxPixel: Int = 160, generation: UUID? = nil) {
        let gen = generation ?? currentGeneration
        for url in urls {
            guard currentGeneration == gen else { return }
            _ = loadSync(url: url, maxPixel: maxPixel, generation: gen)
        }
    }

    // cell loads hop here so SwiftUI .task cancellation can drop the result
    static func load(url: URL, maxPixel: Int = 160, generation: UUID) async -> NSImage? {
        if let hit = image(for: url, maxPixel: maxPixel) { return hit }
        return await withCheckedContinuation { continuation in
            prefetchQueue.async {
                let loaded = loadSync(url: url, maxPixel: maxPixel, generation: generation)
                continuation.resume(returning: loaded)
            }
        }
    }

    static func loadSync(url: URL, maxPixel: Int = 160, generation: UUID? = nil) -> NSImage? {
        if let hit = image(for: url, maxPixel: maxPixel) { return hit }
        if let generation, currentGeneration != generation { return nil }
        guard let cgImage = decodeCGThumbnail(url: url, maxPixel: maxPixel) else { return nil }
        if let generation, currentGeneration != generation { return nil }
        let image = NSImage(cgImage: cgImage,
                            size: NSSize(width: cgImage.width, height: cgImage.height))
        store(image, for: url, maxPixel: maxPixel)
        return image
    }

    private static func decodeCGThumbnail(url: URL, maxPixel: Int) -> CGImage? {
        // reading an iCloud placeholder downloads the whole file; show the
        // placeholder cell instead until apply brings the picture down
        guard !WallpaperService.needsCloudDownload(url) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func key(_ url: URL, _ maxPixel: Int) -> NSString {
        "\(url.standardizedFileURL.path)#\(maxPixel)" as NSString
    }
}
