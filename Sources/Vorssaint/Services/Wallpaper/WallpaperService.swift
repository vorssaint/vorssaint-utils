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

    @Published private var catalog = WallpaperSupport.Catalog()
    @Published private(set) var ownSources: [OwnSource] = []
    @Published private var collectionSelection: WallpaperSupport.CollectionSelection
    @Published private(set) var lastError: String?
    @Published private(set) var appliedPath: String?
    @Published private(set) var isLoading = false
    // true while materializing an iCloud still or finishing apply
    @Published private(set) var isApplying = false
    @Published private(set) var isDownloading = false
    @Published private(set) var shuffleEnabled: Bool
    @Published private(set) var shuffleMinutes: Int
    @Published private(set) var followsSystemAppearance: Bool
    @Published private(set) var systemAppearance: WallpaperAppearance?
    @Published private(set) var unavailableAppearance: WallpaperAppearance?
    @Published private(set) var folders: [WallpaperFolderAssignment] = []
    @Published private(set) var folderAddFailed = false
    // bumps when thumb generation changes so cell .task restarts
    @Published private(set) var thumbEpoch = 0

    private var ownBookmarks: [Data] = []
    private var appearanceBookmarks: [WallpaperAppearance: [Data]] = [:]
    private var retainedFolderBookmarks: [Data] = []
    private var lastAppearancePaths: [String: String] = [:]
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
    private var appearanceTask: Task<Void, Never>?
    private var appearanceObserver: AnyCancellable?
    private var applyQueue = WallpaperApplyQueue()
    private enum AutomaticChange {
        case appearance
        case shuffle
    }
    private var automaticApply: AutomaticChange?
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
        followsSystemAppearance = defaults.bool(forKey: DefaultsKey.wallpaperFollowsSystemAppearance)
        collectionSelection = WallpaperSupport.CollectionSelection(
            savedCollection: defaults.string(forKey: DefaultsKey.wallpaperFilter),
            savedAppearance: defaults.string(forKey: DefaultsKey.wallpaperBrowseAppearance)
        )
        for appearance in WallpaperAppearance.allCases {
            appearanceBookmarks[appearance] = defaults.array(forKey: Self.bookmarksKey(for: appearance)) as? [Data]
                ?? []
        }
        retainedFolderBookmarks = defaults.array(forKey: DefaultsKey.wallpaperRetainedFolderBookmarks) as? [Data] ?? []
        lastAppearancePaths = defaults.object(forKey: DefaultsKey.wallpaperLastAppearancePaths) as? [String: String] ?? [:]
        loadBookmarks()
        loadExclusions()
    }

    var isAvailable: Bool { AppFeature.wallpaper.isAvailable }

    // Unreachable images and image bookmarks without a gallery cell.
    var removableChipSources: [OwnSource] {
        let files = ownSources.filter { !$0.isFolder }
        if isLoading {
            return files.filter { !$0.isReachable }
        }
        let ownIDs = Set(catalog.entries(for: .gallery).map(\.id))
        return files.filter { source in
            if !source.isReachable { return true }
            guard let path = pathByFileBookmark[source.bookmark] else { return true }
            return !ownIDs.contains(path)
        }
    }

    var filter: WallpaperSupport.Filter { collectionSelection.selected }

    func entries(for filter: WallpaperSupport.Filter) -> [WallpaperSupport.Entry] {
        catalog.entries(for: filter)
    }

    func canRemoveFromGallery(_ entry: WallpaperSupport.Entry) -> Bool {
        entry.source == .own && catalog.standard.contains { $0.id == entry.id && $0.source == .own }
    }

    func hasFolders(for appearance: WallpaperAppearance) -> Bool {
        appearanceBookmarks[appearance]?.isEmpty == false
    }

    var shuffleFilter: WallpaperSupport.Filter {
        switch shuffleSource(for: systemAppearance) {
        case .collection(let filter): return filter
        case .folders(.light): return .light
        case .folders(.dark): return .dark
        }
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
            stopFollowingAppearance()
            cancelApply()
            stopAccessing()
            cachedApple = nil
            bumpThumbGeneration()
            WallpaperThumbnailCache.clear()
            // keep bookmarks (settings intact on reinstall); clear live catalog only
            ownSources = []
            catalog = WallpaperSupport.Catalog()
            folders = []
            folderAddFailed = false
            lastError = nil
            appliedPath = nil
            isLoading = false
            WallpaperStore.removeBackup()
            return
        }
        WallpaperStore.migrateLegacyBackupIfNeeded()
        startFollowingAppearance()
        if shuffleTask == nil { restartShuffleTimer() }
        if galleryLifecycle.isVisible { refresh(forceAppleRescan: false) }
    }

    func suspend() {
        stopAccessing()
    }

    func setFilter(_ filter: WallpaperSupport.Filter) {
        guard self.filter != filter else { return }
        collectionSelection.select(filter)
        UserDefaults.standard.set(collectionSelection.fallback.rawValue, forKey: DefaultsKey.wallpaperFilter)
        UserDefaults.standard.set(filter.appearance?.rawValue ?? "", forKey: DefaultsKey.wallpaperBrowseAppearance)
    }

    func setShuffleEnabled(_ enabled: Bool) {
        guard isAvailable, shuffleEnabled != enabled else { return }
        shuffleEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: DefaultsKey.wallpaperShuffleEnabled)
        if !enabled, automaticApply == .shuffle { cancelApply() }
        restartShuffleTimer()
    }

    func setShuffleMinutes(_ minutes: Int) {
        guard isAvailable, WallpaperShuffle.validMinutes.contains(minutes), shuffleMinutes != minutes
        else { return }
        shuffleMinutes = minutes
        UserDefaults.standard.set(minutes, forKey: DefaultsKey.wallpaperShuffleMinutes)
        restartShuffleTimer()
    }

    func setFollowsSystemAppearance(_ enabled: Bool) {
        guard isAvailable, followsSystemAppearance != enabled else { return }
        followsSystemAppearance = enabled
        UserDefaults.standard.set(enabled, forKey: DefaultsKey.wallpaperFollowsSystemAppearance)
        if enabled {
            startFollowingAppearance()
        } else {
            stopFollowingAppearance()
            if automaticApply == .shuffle { cancelApply() }
            restartShuffleTimer()
        }
    }

    private static func currentSystemAppearance() -> WallpaperAppearance {
        let isDark = QuickTogglesService.readSystemAppearanceIsDark()
            ?? (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
        return isDark ? .dark : .light
    }

    private func startFollowingAppearance() {
        guard followsSystemAppearance, appearanceObserver == nil else { return }
        let themeChanges = DistributedNotificationCenter.default().publisher(
            for: Notification.Name("AppleInterfaceThemeChangedNotification")
        )
        let wakes = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
        appearanceObserver = themeChanges.merge(with: wakes)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateSystemAppearance() }
        updateSystemAppearance()
    }

    private func stopFollowingAppearance() {
        appearanceObserver = nil
        cancelAppearanceMatch()
        systemAppearance = nil
        unavailableAppearance = nil
    }

    private func updateSystemAppearance() {
        guard isAvailable, followsSystemAppearance else { return }
        let appearance = Self.currentSystemAppearance()
        guard appearance != systemAppearance else { return }
        systemAppearance = appearance
        matchSystemAppearance()
    }

    private func cancelAppearanceMatch() {
        appearanceTask?.cancel()
        appearanceTask = nil
        if automaticApply == .appearance { cancelApply() }
    }

    private func matchSystemAppearance() {
        cancelAppearanceMatch()
        if automaticApply == .shuffle { cancelApply() }
        unavailableAppearance = nil
        if let systemAppearance, hasFolders(for: systemAppearance) {
            let pending = applyQueue.lastApply
            appearanceTask = Task { @MainActor [weak self] in
                await pending?.value
                await self?.changeWallpaper(.appearance)
            }
        }
        restartShuffleTimer()
    }

    private func restartShuffleTimer() {
        shuffleTask?.cancel()
        shuffleTask = nil
        guard isAvailable, shuffleEnabled else { return }
        let interval = Duration.seconds(shuffleMinutes * 60)
        let matching = appearanceTask
        let applying = applyQueue.lastApply
        shuffleTask = Task { @MainActor [weak self] in
            await matching?.value
            await applying?.value
            await WallpaperShuffle.run(every: interval) { [weak self] in
                await self?.changeWallpaper(.shuffle)
            }
        }
    }

    private var automaticSource: WallpaperShuffle.Source {
        shuffleSource(for: followsSystemAppearance ? Self.currentSystemAppearance() : nil)
    }

    private func shuffleSource(for appearance: WallpaperAppearance?) -> WallpaperShuffle.Source {
        WallpaperShuffle.Source(
            appearance: appearance, folderBookmarks: appearanceBookmarks, collection: collectionSelection.fallback
        )
    }

    private func automaticBookmarks(for source: WallpaperShuffle.Source) -> [WallpaperFolderRole: [Data]] {
        switch source {
        case .folders(let appearance):
            return [WallpaperFolderRole(appearance): appearanceBookmarks[appearance] ?? []]
        case .collection(.all):
            return [.gallery: ownBookmarks, .light: appearanceBookmarks[.light] ?? [],
                    .dark: appearanceBookmarks[.dark] ?? []]
        case .collection(.gallery):
            return [.gallery: ownBookmarks]
        case .collection:
            return [:]
        }
    }

    @MainActor
    private func changeWallpaper(_ change: AutomaticChange) async {
        let scheduled = change == .shuffle
        guard isAvailable, !isApplying, !Task.isCancelled, !scheduled || shuffleEnabled else { return }
        // Automatic changes cover the visible Space on every display. The
        // existing toggle also applies the image to the remaining Spaces.
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let currentPaths = screens.map {
            NSWorkspace.shared.desktopImageURL(for: $0)?.standardizedFileURL.path
        }
        let source = automaticSource
        let appearance: WallpaperAppearance?
        switch source {
        case .collection:
            guard scheduled else { return }
            appearance = nil
        case .folders(let mode):
            appearance = mode
        }
        let bookmarks = automaticBookmarks(for: source)
        let exclusions = bookmarks[.gallery] != nil ? excludedOwnPaths : []
        let rememberedPath = appearance.flatMap { lastAppearancePaths[$0.rawValue] }

        // Use the gallery's file rules without opening a viewer or generating
        // thumbnails. Resolve folders on demand to pick up disk changes.
        let appleCache = cachedApple
        let shouldShuffle = shuffleEnabled
        let scan = Task.detached(priority: .utility) {
            let roots = bookmarks.mapValues(Self.resolveBookmarks)
            let scopedRoots = roots.values.joined().filter { $0.startAccessingSecurityScopedResource() }
            let entries: [WallpaperSupport.Entry]
            var apple: [WallpaperSupport.Entry]?
            switch source {
            case .collection(let collection):
                if !Task.isCancelled {
                    apple = appleCache ?? WallpaperSupport.enumerateAppleEntries()
                }
                entries = WallpaperSupport.catalog(apple: apple ?? [], roots: roots, galleryExclusions: exclusions) {
                    !Task.isCancelled
                }.entries(for: collection)
            case .folders(let mode):
                entries = WallpaperSupport.ownEntries(in: roots[WallpaperFolderRole(mode)] ?? [],
                                                      excluding: [], foldersOnly: true) {
                    !Task.isCancelled
                }
            }
            let usable = entries.filter { !Task.isCancelled && Self.canShuffle($0.imageURL) }
            let selection = WallpaperShuffle.select(in: usable, currentPaths: currentPaths,
                                                    scheduled: scheduled, shuffle: shouldShuffle,
                                                    rememberedPath: rememberedPath)
            return (apple, scopedRoots, selection)
        }
        let (apple, scopedRoots, selection) = await withTaskCancellationHandler {
            await scan.value
        } onCancel: {
            scan.cancel()
        }
        defer { scopedRoots.forEach { $0.stopAccessingSecurityScopedResource() } }
        guard !Task.isCancelled, isAvailable, !isApplying, source == automaticSource,
              !scheduled || shuffleEnabled, bookmarks == automaticBookmarks(for: source),
              bookmarks[.gallery] == nil || exclusions == excludedOwnPaths else { return }
        if cachedApple == nil { cachedApple = apple }
        if let appearance {
            unavailableAppearance = selection == .unavailable ? appearance : nil
            if selection == .keepCurrent, let path = currentPaths.first ?? nil,
               currentPaths.allSatisfy({ $0 == path }) {
                rememberAppliedPath(path, for: appearance)
            }
        }

        guard case .apply(let entry) = selection else { return }
        await apply(entry, on: NSScreen.screens, automaticChange: change, appearance: appearance)?.value
    }

    func prefetchNearbyPages(for filter: WallpaperSupport.Filter, around page: Int) {
        let visible = entries(for: filter)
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
            catalog = WallpaperSupport.Catalog()
            isLoading = false
            return
        }
        guard galleryLifecycle.isVisible else { return }
        let resolved = resolveSourceURLs()
        var roots: [WallpaperFolderRole: [URL]] = [:]
        for role in WallpaperFolderRole.allCases {
            roots[role] = bookmarks(for: role).compactMap { resolved[$0] }
        }
        startAccessing(Array(resolved.values))
        rebuildSources(from: resolved)
        let excluded = excludedOwnPaths
        let appleCache = forceAppleRescan ? nil : cachedApple
        let token = galleryLifecycle.invalidate()
        bumpThumbGeneration()
        isLoading = true
        let collectionRoots = roots

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let apple = appleCache ?? WallpaperSupport.enumerateAppleEntries()
            guard self?.galleryLifecycle.accepts(token) == true else { return }

            let scanned = WallpaperSupport.catalog(apple: apple, roots: collectionRoots, galleryExclusions: excluded) {
                self?.galleryLifecycle.accepts(token) == true
            }
            guard self?.galleryLifecycle.accepts(token) == true else { return }

            DispatchQueue.main.async {
                guard let self, self.galleryLifecycle.accepts(token) else { return }
                if appleCache == nil {
                    self.cachedApple = apple
                }
                self.catalog = scanned
                self.isLoading = false
                self.prefetchNearbyPages(for: self.filter, around: 1)
            }
        }
    }

    @MainActor
    func apply(_ entry: WallpaperSupport.Entry) {
        guard isAvailable else { return }
        cancelAppearanceMatch()
        let active = Self.currentSystemAppearance()
        let path = entry.imageURL.standardizedFileURL.path
        let appearsInActiveMode = catalog.appearance[active]?.contains {
            $0.imageURL.standardizedFileURL.path == path
        } == true
        let appearance = filter.appearance ?? (appearsInActiveMode ? active : nil)
        if apply(entry, on: targetScreens(), automaticChange: nil, appearance: appearance) != nil {
            restartShuffleTimer()
        }
    }

    private func cancelApply() {
        let cancelled = UUID()
        applyToken = cancelled
        setApplyGeneration(cancelled)
        isApplying = false
        automaticApply = nil
        isDownloading = false
    }

    @MainActor
    private func apply(_ entry: WallpaperSupport.Entry, on chosen: [NSScreen],
                       automaticChange: AutomaticChange?, appearance: WallpaperAppearance?) -> Task<Void, Never>? {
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
        automaticApply = automaticChange
        return applyQueue.enqueue { [weak self] in
            guard let self, self.isAvailable, self.applyToken == token else { return }
            defer {
                if self.applyToken == token {
                    self.isApplying = false
                    self.automaticApply = nil
                    self.isDownloading = false
                }
            }

            if automaticChange != nil {
                guard Self.canShuffle(url) else { return }
            } else if !(await self.ensureLocalFile(url, token: token)) {
                guard self.isAvailable, self.applyToken == token else { return }
                self.lastError = FeatureStrings.wallpaper(L10n.shared.language).downloadFailed
                return
            }
            guard self.isAvailable, self.applyToken == token else { return }

            let currentOK = await self.setDesktopImage(url, on: chosen, token: token,
                                                       refreshSameImage: automaticChange == nil)
            guard self.isAvailable, self.applyToken == token else { return }

            // For automatic changes, AppKit must accept the image on the visible Spaces
            // before it can be persisted for the other Spaces.
            if applyAll && (automaticChange == nil || currentOK) {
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
                    if let appearance { self.rememberAppliedPath(url.path, for: appearance) }
                }
                // store patch miss keeps current-space apply; do not banner as failure
                if !allOK && !currentOK {
                    self.lastError = FeatureStrings.wallpaper(L10n.shared.language).applyFailed
                }
                return
            }

            if currentOK {
                self.appliedPath = url.path
                if let appearance { self.rememberAppliedPath(url.path, for: appearance) }
            } else {
                self.lastError = FeatureStrings.wallpaper(L10n.shared.language).applyFailed
            }
        }
    }

    private func rememberAppliedPath(_ path: String, for appearance: WallpaperAppearance) {
        guard lastAppearancePaths[appearance.rawValue] != path else { return }
        lastAppearancePaths[appearance.rawValue] = path
        UserDefaults.standard.set(lastAppearancePaths, forKey: DefaultsKey.wallpaperLastAppearancePaths)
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

    func addFolder(inNotch: Bool, for role: WallpaperFolderRole = .gallery) {
        guard isAvailable else { return }
        if let openPanel { bringForward(openPanel, inNotch: inNotch); return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        let text = FeatureStrings.wallpaper(L10n.shared.language)
        panel.message = role.appearance.map { text.appearanceTitle($0) } ?? text.addFolderPrompt
        present(panel, inNotch: inNotch) { [weak self] urls in
            guard let self, self.isAvailable else { return }
            self.rememberFolders(urls, for: role)
        }
    }

    // keeps the island open while a picker is up, like its other choosers
    var isChoosingSource: Bool { openPanel != nil }

    func openSystemWallpaperSettings() {
        guard let url = WallpaperSupport.systemWallpaperSettingsURL else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Bookmarks

    private static func bookmarksKey(for appearance: WallpaperAppearance) -> String {
        switch appearance {
        case .light: return DefaultsKey.wallpaperLightFolderBookmarks
        case .dark: return DefaultsKey.wallpaperDarkFolderBookmarks
        }
    }

    private func bookmarks(for role: WallpaperFolderRole) -> [Data] {
        if let appearance = role.appearance {
            return appearanceBookmarks[appearance] ?? []
        }
        return ownBookmarks
    }

    private func rememberFolders(_ urls: [URL], for role: WallpaperFolderRole) {
        var bookmarks = bookmarks(for: role)
        var failed = false
        var paths = Set(Self.resolveBookmarks(bookmarks).map { $0.standardizedFileURL.path })
        for url in urls {
            let path = url.standardizedFileURL.path
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                failed = true
                continue
            }
            if !paths.contains(path) {
                guard let data = Self.makeBookmark(for: url) else {
                    failed = true
                    continue
                }
                bookmarks.append(data)
                paths.insert(path)
            }
            if role == .gallery {
                // Explicitly re-adding a folder restores its hidden Gallery pictures.
                excludedOwnPaths = excludedOwnPaths.filter { !$0.hasPrefix(path + "/") }
            }
        }
        if role == .gallery { persistExclusions() }
        folderAddFailed = failed
        updateFolderBookmarks([role: bookmarks])
    }

    func setFolderAssignment(_ included: Bool, for id: WallpaperFolderAssignment.ID, role: WallpaperFolderRole) {
        guard isAvailable, let folder = folders.first(where: { $0.id == id }) else { return }
        let current = bookmarks(for: role)
        let updated = folder.updating(current, for: role, included: included)
        guard updated != current else { return }
        if !included, folder.bookmarks.count == 1, folder.retainedBookmarks.isEmpty,
           let bookmark = folder.preferredBookmark {
            retainedFolderBookmarks.append(bookmark)
            persistRetainedFolders()
        }
        updateFolderBookmarks([role: updated])
    }

    func removeFolder(_ id: WallpaperFolderAssignment.ID) -> WallpaperFolderAssignment? {
        guard isAvailable, let folder = folders.first(where: { $0.id == id }) else { return nil }
        let updates = folder.bookmarks.map { role, removed in
            (role, bookmarks(for: role).filter { !removed.contains($0) })
        }
        retainedFolderBookmarks.removeAll { folder.retainedBookmarks.contains($0) }
        persistRetainedFolders()
        updateFolderBookmarks(Dictionary(uniqueKeysWithValues: updates))
        return folder
    }

    func restoreFolder(_ folder: WallpaperFolderAssignment) {
        guard isAvailable else { return }
        for bookmark in folder.retainedBookmarks where !retainedFolderBookmarks.contains(bookmark) {
            retainedFolderBookmarks.append(bookmark)
        }
        persistRetainedFolders()
        let updates = folder.bookmarks.map { role, restored in
            let current = bookmarks(for: role)
            return (role, current + restored.filter { !current.contains($0) })
        }
        updateFolderBookmarks(Dictionary(uniqueKeysWithValues: updates))
    }

    private func persistRetainedFolders() {
        UserDefaults.standard.set(retainedFolderBookmarks, forKey: DefaultsKey.wallpaperRetainedFolderBookmarks)
    }

    private func updateFolderBookmarks(_ updates: [WallpaperFolderRole: [Data]]) {
        var rematch = false
        for (role, updated) in updates where updated != bookmarks(for: role) {
            if let appearance = role.appearance {
                appearanceBookmarks[appearance] = updated
                UserDefaults.standard.set(updated, forKey: Self.bookmarksKey(for: appearance))
                rematch = rematch || appearance == systemAppearance
            } else {
                ownBookmarks = updated
                persistBookmarks()
            }
        }
        if rematch, followsSystemAppearance { matchSystemAppearance() }
        refresh()
    }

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
            guard let data = Self.makeBookmark(for: url) else { continue }
            let path = url.standardizedFileURL.path
            // drop older bookmarks that resolve to the same path (Data blobs differ)
            ownBookmarks.removeAll { existing in
                Self.resolveBookmark(existing)?.standardizedFileURL.path == path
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
        refresh(forceAppleRescan: false)
    }

    func removeOwnSource(_ source: OwnSource) {
        guard isAvailable else { return }
        removeOwnBookmark(source.bookmark, knownFolder: source.isFolder)
    }

    // gallery X: drop a file bookmark, or hide one image under a folder bookmark
    func removeOwnEntry(_ entry: WallpaperSupport.Entry) {
        guard isAvailable, canRemoveFromGallery(entry) else { return }
        let path = entry.id
        if let data = fileBookmarkByPath[path] {
            removeOwnBookmark(data, knownFolder: false)
            return
        }
        excludedOwnPaths.insert(path)
        persistExclusions()
        catalog.hideGalleryImage(path)
        refresh()
    }

    private func removeOwnBookmark(_ data: Data, knownFolder: Bool?) {
        if let url = Self.resolveBookmark(data) {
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

    private func rebuildSources(from resolved: [Data: URL]) {
        let unavailable = FeatureStrings.wallpaper(L10n.shared.language).sourceUnavailable
        let knownFolders = Set(appearanceBookmarks.values.joined()).union(retainedFolderBookmarks)
        var fileMap: [String: Data] = [:]
        var pathMap: [Data: String] = [:]
        ownSources = ownBookmarks.enumerated().map { index, data in
            let id = bookmarkIdentity(data, index: index)
            if let url = resolved[data] {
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
                             isFolder: knownFolders.contains(data),
                             isReachable: false,
                             bookmark: data)
        }
        fileBookmarkByPath = fileMap
        pathByFileBookmark = pathMap

        var byRole: [WallpaperFolderRole: [WallpaperFolderAssignment.Source]] = [
            .gallery: ownSources.filter(\.isFolder).map {
                WallpaperFolderAssignment.Source(bookmark: $0.bookmark, url: resolved[$0.bookmark],
                                                 isReachable: $0.isReachable)
            }
        ]
        func folderSource(_ data: Data) -> WallpaperFolderAssignment.Source {
            let url = resolved[data]
            var isDirectory: ObjCBool = false
            let reachable = url.map {
                FileManager.default.fileExists(atPath: $0.path, isDirectory: &isDirectory)
            } == true && isDirectory.boolValue
            return WallpaperFolderAssignment.Source(bookmark: data, url: url, isReachable: reachable)
        }
        for appearance in WallpaperAppearance.allCases {
            byRole[WallpaperFolderRole(appearance)] = (appearanceBookmarks[appearance] ?? []).map(folderSource)
        }
        let grouped = WallpaperFolderAssignment.grouped(byRole, retained: retainedFolderBookmarks.map(folderSource))
        if folders != grouped { folders = grouped }
    }

    // stable ForEach id from bookmark bytes (index is fallback salt only)
    private func bookmarkIdentity(_ data: Data, index: Int) -> String {
        var hasher = Hasher()
        hasher.combine(data)
        return "bm-\(hasher.finalize())-\(index)"
    }

    private func stopAccessing() {
        for url in scopedURLs {
            url.stopAccessingSecurityScopedResource()
        }
        scopedURLs.removeAll()
    }

    private func startAccessing(_ urls: [URL]) {
        stopAccessing()
        var accessed = Set<String>()
        for url in urls {
            let path = url.standardizedFileURL.path
            guard !accessed.contains(path), url.startAccessingSecurityScopedResource() else { continue }
            accessed.insert(path)
            scopedURLs.append(url)
        }
    }

    private func resolveSourceURLs() -> [Data: URL] {
        let allBookmarks = Set(ownBookmarks + Array(appearanceBookmarks.values.joined()) + retainedFolderBookmarks)
        var resolved: [Data: URL] = [:]
        for bookmark in allBookmarks { resolved[bookmark] = Self.resolveBookmark(bookmark) }
        return resolved
    }

    private static func resolveBookmarks(_ bookmarks: [Data]) -> [URL] {
        var result: [URL] = []
        var seen = Set<String>()
        for data in bookmarks {
            guard let url = resolveBookmark(data) else { continue }
            let path = url.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            result.append(url)
        }
        return result
    }

    private static func makeBookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: .withSecurityScope,
                              includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private static func resolveBookmark(_ data: Data) -> URL? {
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
