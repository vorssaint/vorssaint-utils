// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreServices
import Darwin

/// Small lookups for resolving a bundle identifier to a human name and icon,
/// and for listing apps the user might pick. Shared by the auto-quit exception
/// list and the uninstaller.
enum InstalledApps {
    struct InstalledApp: Identifiable, Equatable {
        let id: String
        let name: String
        let bundleID: String?
        let url: URL
        let isSystem: Bool
        /// The other names macOS knows this app by. Filled in only where a
        /// search wants them; every other picker leaves them empty rather than
        /// paying Spotlight for a list nobody is going to type into.
        var alternateNames: [String] = []
        /// What the running process answers to when the row was built from a
        /// process rather than a bundle on disk, so the picker stores exactly
        /// what the taps will compare against.
        var explicitIdentity: String? = nil
        /// Disk space the bundle takes and when Spotlight last saw it opened.
        /// Filled in later by `usage(of:)` for the lists that show them.
        var usage: Usage? = nil

        var identity: String? {
            explicitIdentity ?? bundleID
        }

        var icon: NSImage {
            InstalledApps.icon(forFileAt: url)
        }
    }

    struct Usage: Equatable {
        /// Nil after a completed attempt whose full size could not be read.
        let size: Int64?
        let lastUsed: Date?
    }

    /// Nil means cancellation. An unreadable bundle still has a finished
    /// result, including whatever last-used date Spotlight could provide.
    static func usage(of url: URL, cancel: CleanerSupport.ScanCancellation,
                      lastUsedDate: (URL) -> Date? = spotlightLastUsed,
                      visited: (() -> Void)? = nil) -> Usage? {
        guard !cancel.isCancelled else { return nil }
        let size = allocatedSize(of: url, cancel: cancel, visited: visited)
        guard !cancel.isCancelled else { return nil }
        return Usage(size: size, lastUsed: lastUsedDate(url))
    }

    /// A missing bundle finishes with an unavailable size. Only cancellation
    /// stops the remaining apps from being measured.
    static func measureUsage(of apps: [InstalledApp], cancel: CleanerSupport.ScanCancellation,
                             publish: ([String: Usage]) -> Void) {
        var batch: [String: Usage] = [:]
        for app in apps {
            guard let result = usage(of: app.url, cancel: cancel) else { return }
            batch[app.id] = result
            if batch.count == 8 {
                publish(batch)
                batch.removeAll(keepingCapacity: true)
            }
        }
        if !batch.isEmpty { publish(batch) }
    }

    private static func spotlightLastUsed(_ url: URL) -> Date? {
        guard let item = MDItemCreate(nil, url.path as CFString) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }

    private static func allocatedSize(of url: URL, cancel: CleanerSupport.ScanCancellation,
                                      visited: (() -> Void)?) -> Int64? {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        var total = info.st_blocks * Int64(S_BLKSIZE)
        var hardLinks = Set<UninstallerSupport.FileIdentity>()
        var failed = false
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [],
                                                           options: [], errorHandler: { _, _ in
            failed = true
            return false
        }) else { return nil }
        for case let item as URL in walker {
            guard !cancel.isCancelled, lstat(item.path, &info) == 0 else { return nil }
            let kind = info.st_mode & S_IFMT
            // The enumerator already skips symlink targets. Calling
            // skipDescendants here can skip the next real directory instead.
            if kind == S_IFLNK { continue }
            if kind == S_IFREG, info.st_nlink > 1 {
                let identity = UninstallerSupport.FileIdentity(device: UInt64(bitPattern: Int64(info.st_dev)),
                                                               inode: UInt64(info.st_ino))
                if !hardLinks.insert(identity).inserted { continue }
            }
            total += info.st_blocks * Int64(S_BLKSIZE)
            visited?()
        }
        return failed ? nil : total
    }

    static func url(for bundleID: String) -> URL? {
        if let cached = urlCache.object(forKey: bundleID as NSString) { return cached as URL }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return nil
        }
        urlCache.setObject(url as NSURL, forKey: bundleID as NSString)
        return url
    }

    /// A list entry can also be the path of a program that is not packaged as
    /// an app, which has no bundle identifier to be named by (issue #1009).
    private static func fileURL(forIdentity identity: String) -> URL? {
        guard MouseAppExceptionSupport.isExecutablePathIdentity(identity) else {
            return url(for: identity)
        }
        return URL(fileURLWithPath: identity)
    }

    /// Where a path identity's file sits, spelled from home. Every bundled
    /// Java runtime is displayed as "java" (issue #1009), so the directory is
    /// what tells two of them apart in a list. A bundle identifier names its
    /// app on its own and carries no location.
    static func location(for identity: String) -> String? {
        guard MouseAppExceptionSupport.isExecutablePathIdentity(identity) else { return nil }
        return ((identity as NSString).deletingLastPathComponent as NSString)
            .abbreviatingWithTildeInPath
    }

    /// The file manager spells a bundle's name with its ".app" while the
    /// Finder is set to show every extension. The lists of apps read it
    /// without, as the application walk does.
    static func displayName(fromFinderName finderName: String) -> String {
        var name = finderName
        if name.hasSuffix(".app") { name.removeLast(4) }
        return name
    }

    /// `finderName` is the file manager's name for a path. Only a test passes it.
    static func name(for bundleID: String, finderName: (String) -> String) -> String {
        guard let url = fileURL(forIdentity: bundleID) else { return bundleID }
        return displayName(fromFinderName: finderName(url.path))
    }

    /// The same name, remembered per identity. Lists sort by it on every
    /// render, and every call otherwise pays both a Launch Services lookup and
    /// a localized display-name read from disk.
    static func name(for bundleID: String) -> String {
        if let cached = nameCache.object(forKey: bundleID as NSString) { return cached as String }
        let name = name(for: bundleID) { FileManager.default.displayName(atPath: $0) }
        nameCache.setObject(name as NSString, forKey: bundleID as NSString)
        return name
    }

    static func icon(for bundleID: String) -> NSImage {
        if let url = fileURL(forIdentity: bundleID) {
            return icon(forFileAt: url)
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }

    /// Icons are asked for again every time a row is rebuilt, and an app list
    /// holds more than a hundred of them. The workspace keeps its own cache,
    /// but each call still crosses into it, so the image stays here too in a
    /// bounded cache that empties under memory pressure.
    static func icon(forFileAt url: URL) -> NSImage {
        let path = url.path
        if let cached = iconCache.object(forKey: path as NSString) { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        iconCache.setObject(image, forKey: path as NSString)
        return image
    }

    private static let nameCache: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 512
        return cache
    }()

    private static let urlCache: NSCache<NSString, NSURL> = {
        let cache = NSCache<NSString, NSURL>()
        cache.countLimit = 512
        return cache
    }()

    private static let iconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 512
        return cache
    }()

    /// Apps that belong to the system wherever their bundle really sits. An
    /// app inside these is never offered for uninstalling, and only shows up
    /// in the pickers that ask for system apps too.
    private static let systemPathPrefixes = ["/System/", "/Library/Apple/"]

    /// Apps the user knows well but that no application folder holds. The file
    /// manager cannot reach them by walking, so they are resolved by identity
    /// instead of by a hardcoded path.
    private static let systemBundleIDsOutsideFolders = ["com.apple.finder"]

    static func isSystemApplication(at url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return systemPathPrefixes.contains { path.hasPrefix($0) }
    }

    /// Whether `url` sits somewhere under one of the folders installed apps
    /// live in - /Applications or ~/Applications - at any depth, not just
    /// directly inside them. Matches `installedApplications`'s own walk of
    /// these same two roots, which recurses into subfolders (an installer
    /// that drops its app inside a vendor subfolder, such as
    /// /Applications/Vendor/App.app, is exactly what that walk already
    /// treats as installed) - this used to require the app sit directly in
    /// one of the roots, which meant a bundle `installedApplications` would
    /// list could still be refused here.
    static func isInApplicationsFolder(_ url: URL) -> Bool {
        let containingDirectory = url.deletingLastPathComponent()
            .resolvingSymlinksInPath().standardizedFileURL.path
        let roots = [
            URL(fileURLWithPath: "/Applications").standardizedFileURL.path,
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications")
                .standardizedFileURL.path,
        ]
        return roots.contains { containingDirectory == $0 || containingDirectory.hasPrefix($0 + "/") }
    }

    /// The apps an app ships for people to open, in its own
    /// Contents/Applications folder, where Xcode keeps Instruments, FileMerge
    /// and its other tools, and in Contents/Developer/Applications, where it
    /// keeps Simulator. Helpers anywhere else in a bundle, such as login
    /// items or a browser's renderer apps, are not apps a person opens.
    static func bundledApplications(in appURL: URL, fileManager fm: FileManager = .default) -> [URL] {
        ["Contents/Applications", "Contents/Developer/Applications"].flatMap { relativePath -> [URL] in
            let folder = appURL.appendingPathComponent(relativePath, isDirectory: true)
            guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return [] }
            return names.filter { $0.lowercased().hasSuffix(".app") }.sorted()
                .map { folder.appendingPathComponent($0, isDirectory: true) }
        }
    }

    /// CoreServices keeps user-facing tools such as Keychain Access in its
    /// Applications folder. Walking the parent would also expose system helpers.
    static func applicationRoots(includeSystemApplications: Bool,
                                 homeDirectory: String) -> [URL] {
        var roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: homeDirectory, isDirectory: true)
                .appendingPathComponent("Applications", isDirectory: true),
        ]
        if includeSystemApplications {
            roots.append(URL(fileURLWithPath: "/System/Applications", isDirectory: true))
            roots.append(URL(fileURLWithPath: "/System/Library/CoreServices/Applications",
                             isDirectory: true))
        }
        return roots
    }

    /// `includeBundledApplications` adds the tools apps ship for people, for
    /// a search that should find them. Pickers that act on whole apps, such as
    /// the uninstaller's, leave them out. Explicit roots replace both the
    /// default folders and the separate Finder lookup.
    ///
    /// The walk of the application folders is the expensive part — a Mac with
    /// vendor folders beside its apps holds tens of thousands of files, and
    /// every picker used to walk them again (~200 ms here). Its result is kept
    /// until the folders change, while the paths this call was given are still
    /// merged fresh, so a copy of an app kept in the home folder, or a test's
    /// fixture roots, never reads a stale answer.
    static func installedApplications(includeSystemApplications: Bool = false,
                                      includeBundledApplications: Bool = false,
                                      spotlightPaths: [String] = [],
                                      roots folders: [URL]? = nil) -> [InstalledApp] {
        let fm = FileManager.default
        let walk: FolderScan
        if let folders {
            walk = applicationFolderScan(includeSystemApplications: includeSystemApplications,
                                         includeBundledApplications: includeBundledApplications,
                                         roots: folders)
        } else {
            walk = cachedApplicationFolderScan(
                includeSystemApplications: includeSystemApplications,
                includeBundledApplications: includeBundledApplications)
        }
        var seen = walk.seen
        var apps = walk.apps

        // With no paths to merge the walk already answers, and it is sorted
        // the same way as the final list, so rebuilding it would only re-sort.
        guard !spotlightPaths.isEmpty else { return apps }

        for path in applicationScanPaths(folderPaths: [],
                                         spotlightPaths: spotlightPaths,
                                         homeDirectory: NSHomeDirectory()) {
            let url = URL(fileURLWithPath: path)
            guard fm.fileExists(atPath: path),
                  seen.insert(url.standardizedFileURL.path).inserted else { continue }
            apps.append(app(at: url, fileManager: fm))
            // A copy of Xcode kept in the home folder ships the same tools as
            // one in an application folder.
            guard includeBundledApplications else { continue }
            for tool in bundledApplications(in: url, fileManager: fm)
            where seen.insert(tool.resolvingSymlinksInPath().standardizedFileURL.path).inserted {
                apps.append(app(at: tool, fileManager: fm))
            }
        }

        return apps.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// What one walk of the application folders found, and the paths it
    /// already holds, so a merge can tell a second copy of an app from a new one.
    private struct FolderScan {
        let apps: [InstalledApp]
        let seen: Set<String>
        let storedAt: Date
    }

    private struct FolderScanKey: Hashable {
        let includeSystemApplications: Bool
        let includeBundledApplications: Bool
    }

    private static let folderScanLock = NSLock()
    private static var folderScans: [FolderScanKey: FolderScan] = [:]
    private static var folderScanGeneration = 0
    private static var folderWatcher: ApplicationFolderWatcher?

    private static func cachedApplicationFolderScan(includeSystemApplications: Bool,
                                                    includeBundledApplications: Bool) -> FolderScan {
        let key = FolderScanKey(includeSystemApplications: includeSystemApplications,
                                includeBundledApplications: includeBundledApplications)
        // The watcher normally clears the cache the moment a folder changes;
        // the age limit is the fallback for a volume that delivers no events.
        let (cached, generation) = folderScanLock.withLock {
            // Start watching before the walk, so a folder change that lands
            // while the walk runs invalidates its answer instead of waiting
            // for the next event after the stream was created.
            if folderWatcher == nil {
                folderWatcher = ApplicationFolderWatcher(paths: [
                    "/Applications",
                    NSHomeDirectory() + "/Applications",
                    "/System/Applications",
                    "/System/Library/CoreServices/Applications",
                ])
            }
            return (folderScans[key], folderScanGeneration)
        }
        if let cached, Date().timeIntervalSince(cached.storedAt) < folderScanMaximumAge {
            return cached
        }
        let scan = applicationFolderScan(includeSystemApplications: includeSystemApplications,
                                         includeBundledApplications: includeBundledApplications,
                                         roots: nil)
        folderScanLock.withLock {
            // A folder change or an uninstall that landed while the walk ran
            // makes this answer already stale. Leave it out of the cache so
            // the next caller walks again instead of hiding the change for
            // the full age limit.
            if folderScanGeneration == generation {
                folderScans[key] = scan
            }
        }
        return scan
    }

    /// How long an answer survives without a folder event. Long enough that
    /// the walk is rare, short enough that a missed event cannot hide an app
    /// for the rest of the session.
    private static let folderScanMaximumAge: TimeInterval = 300

    /// Drops every remembered walk. Called when one of the application folders
    /// changes, and by anything that knows it altered an installed app.
    static func invalidateApplicationFolders() {
        folderScanLock.withLock {
            folderScanGeneration &+= 1
            folderScans.removeAll(keepingCapacity: true)
        }
        nameCache.removeAllObjects()
        iconCache.removeAllObjects()
        urlCache.removeAllObjects()
    }

    private static func applicationFolderScan(includeSystemApplications: Bool,
                                              includeBundledApplications: Bool,
                                              roots folders: [URL]?) -> FolderScan {
        let fm = FileManager.default
        let roots = folders ?? applicationRoots(includeSystemApplications: includeSystemApplications,
                                                homeDirectory: NSHomeDirectory())
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        var seen = Set<String>()
        var apps: [InstalledApp] = []

        for root in roots where fm.fileExists(atPath: root.path) {
            // Hidden entries are deliberately NOT skipped: the browser that
            // ships with macOS lives on the system volume and is exposed in
            // /Applications as a hidden symlink, so skipping them left it out
            // of every picker. Only bundles ending in .app are taken anyway.
            guard let enumerator = fm.enumerator(at: root,
                                                includingPropertiesForKeys: keys,
                                                options: [.skipsPackageDescendants]) else {
                continue
            }
            for case let found as URL in enumerator {
                guard found.pathExtension == "app" else { continue }
                let shipped = includeBundledApplications ? bundledApplications(in: found, fileManager: fm) : []
                for url in [found] + shipped {
                    // A link's target decides whether the app is the system's:
                    // the path inside the application folder says nothing.
                    let resolved = url.resolvingSymlinksInPath()
                    let isSystemApp = isSystemApplication(at: url)
                    guard includeSystemApplications || !isSystemApp else { continue }
                    guard seen.insert(resolved.standardizedFileURL.path).inserted else { continue }
                    apps.append(app(at: url, fileManager: fm))
                }
            }
        }

        if includeSystemApplications, folders == nil {
            for bundleID in systemBundleIDsOutsideFolders {
                guard let url = url(for: bundleID),
                      seen.insert(url.resolvingSymlinksInPath().standardizedFileURL.path).inserted else {
                    continue
                }
                apps.append(app(at: url, fileManager: fm))
            }
        }

        apps.sort {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return FolderScan(apps: apps, seen: seen, storedAt: Date())
    }

    /// Merges the normal Applications folders with shallow Spotlight results
    /// from the user's home. Deep build products, hidden folders, nested apps
    /// and system-owned bundles are not installed apps a person should see.
    static func applicationScanPaths(folderPaths: [String],
                                     spotlightPaths: [String],
                                     homeDirectory: String) -> [String] {
        let home = URL(fileURLWithPath: homeDirectory)
            .resolvingSymlinksInPath()
            .standardizedFileURL.path
        let homePrefix = home.hasSuffix("/") ? home : home + "/"
        var seen = Set<String>()
        var result: [String] = []

        func append(_ path: String, fromSpotlight: Bool) {
            let url = URL(fileURLWithPath: path)
                .resolvingSymlinksInPath()
                .standardizedFileURL
            let normalized = url.path
            guard url.pathExtension.lowercased() == "app",
                  !isSystemApplication(at: url),
                  !normalized.split(separator: "/").dropLast().contains(where: {
                      $0.lowercased().hasSuffix(".app")
                  }) else { return }

            if fromSpotlight {
                guard normalized.hasPrefix(homePrefix) else { return }
                let components = normalized.dropFirst(homePrefix.count).split(separator: "/")
                let folders = components.dropLast()
                guard (1...3).contains(components.count),
                      components.first?.lowercased() != "library",
                      !folders.contains(where: { $0.hasPrefix(".") }) else { return }
            }

            guard seen.insert(normalized).inserted else { return }
            result.append(normalized)
        }

        folderPaths.forEach { append($0, fromSpotlight: false) }
        spotlightPaths.forEach { append($0, fromSpotlight: true) }
        return result
    }

    private static func app(at url: URL, fileManager fm: FileManager) -> InstalledApp {
        var name = fm.displayName(atPath: url.path)
        if name.hasSuffix(".app") { name.removeLast(4) }
        return InstalledApp(id: url.standardizedFileURL.path,
                            name: name,
                            bundleID: Bundle(url: url)?.bundleIdentifier,
                            url: url,
                            isSystem: isSystemApplication(at: url))
    }

    /// A program with no .app bundle (a runtime a game launcher starts, issue #865)
    /// is listed only for lists that store path identities, because a list that
    /// takes only apps would drop the pick silently and show a row that does nothing.
    static func runningApplication(activationPolicy: NSApplication.ActivationPolicy,
                                   bundleID: String?,
                                   bundleURL: URL?,
                                   executableURL: URL?,
                                   localizedName: String?,
                                   acceptsExecutables: Bool) -> InstalledApp? {
        guard activationPolicy == .regular else { return nil }

        if let bundleID, bundleID.isEmpty { return nil }
        let isAppBundle = bundleURL?.pathExtension.caseInsensitiveCompare("app") == .orderedSame

        if let bundleID, let bundleURL, isAppBundle {
            let name = localizedName ?? FileManager.default.displayName(atPath: bundleURL.path)
            return InstalledApp(id: bundleURL.standardizedFileURL.path,
                                name: name,
                                bundleID: bundleID,
                                url: bundleURL,
                                isSystem: isSystemApplication(at: bundleURL),
                                explicitIdentity: nil)
        }

        guard acceptsExecutables, let executableURL else { return nil }
        guard let identity = MouseAppExceptionSupport.identity(
            bundleID: bundleID,
            executablePath: executableURL.path
        ) else { return nil }

        let isPathIdentity = MouseAppExceptionSupport.isExecutablePathIdentity(identity)
        let url = isPathIdentity ? URL(fileURLWithPath: identity) : executableURL
        let name = localizedName ?? FileManager.default.displayName(atPath: url.path)

        return InstalledApp(id: identity,
                            name: name,
                            bundleID: isPathIdentity ? nil : identity,
                            url: url,
                            isSystem: isSystemApplication(at: url),
                            explicitIdentity: identity)
    }

    static func runningApplication(_ app: NSRunningApplication,
                                   acceptsExecutables: Bool) -> InstalledApp? {
        runningApplication(activationPolicy: app.activationPolicy,
                           bundleID: app.bundleIdentifier,
                           bundleURL: app.bundleURL,
                           executableURL: app.executableURL,
                           localizedName: app.localizedName,
                           acceptsExecutables: acceptsExecutables)
    }

    static func deduplicatedAndFiltered(_ apps: [InstalledApp],
                                        excluding excludedIdentities: Set<String>) -> [InstalledApp] {
        var seen = Set<String>()
        return apps.filter { app in
            guard let identity = app.identity,
                  !excludedIdentities.contains(identity),
                  seen.insert(identity).inserted else { return false }
            return true
        }.sorted {
            let byName = $0.name.localizedCaseInsensitiveCompare($1.name)
            // Equal display names — three runtimes all named "java" — fall
            // back to the identity so the rows hold one order between renders.
            return byName == .orderedSame
                ? ($0.identity ?? "") < ($1.identity ?? "")
                : byName == .orderedAscending
        }
    }

    static func installedBundleApplications(excluding excludedBundleIDs: Set<String>,
                                            includeRunningApplications: Bool = false,
                                            acceptsExecutables: Bool = false) -> [InstalledApp] {
        var apps = installedApplications(includeSystemApplications: true)
        if includeRunningApplications {
            apps += NSWorkspace.shared.runningApplications.compactMap { runningApp in
                runningApplication(runningApp, acceptsExecutables: acceptsExecutables)
            }
        }

        return deduplicatedAndFiltered(apps, excluding: excludedBundleIDs)
    }
}

/// How the uninstaller's app list is ordered. Size puts the biggest first;
/// last used puts the apps opened longest ago (or never) first, so the ones
/// nobody needs are at the top. Apps still being measured always sit last.
enum AppListSort: Hashable {
    case name, size, lastUsed

    /// Ties always fall back to the name, so rows never swap places at random.
    private static func byName(_ lhs: InstalledApps.InstalledApp, _ rhs: InstalledApps.InstalledApp) -> Bool {
        lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
    }

    static func sorted(_ apps: [InstalledApps.InstalledApp], by order: AppListSort) -> [InstalledApps.InstalledApp] {
        switch order {
        case .name:
            return apps
        case .size:
            return apps.sorted { lhs, rhs in
                let (a, b) = (lhs.usage?.size ?? -1, rhs.usage?.size ?? -1)
                if a != b { return a > b }
                if (lhs.usage == nil) != (rhs.usage == nil) { return lhs.usage != nil }
                return byName(lhs, rhs)
            }
        case .lastUsed:
            return apps.sorted { lhs, rhs in
                switch (lhs.usage, rhs.usage) {
                case (nil, nil): return byName(lhs, rhs)
                case (nil, _): return false
                case (_, nil): return true
                case let (left?, right?):
                    let (a, b) = (left.lastUsed ?? .distantPast, right.lastUsed ?? .distantPast)
                    return a != b ? a < b : byName(lhs, rhs)
                }
            }
        }
    }
}

/// Tells `InstalledApps` when an application folder changed, so a list built a
/// moment ago never hides an app that was just installed or keeps one that
/// was just removed. One recursive stream per folder, at a latency that hides
/// a burst of installer writes behind a single walk.
private final class ApplicationFolderWatcher {
    private var stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "com.vorssaint.installed-apps-folders")

    init(paths: [String]) {
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return }
        var context = FSEventStreamContext(version: 0,
                                           info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let created = FSEventStreamCreate(
            nil,
            { _, info, _, _, _, _ in
                guard let info else { return }
                Unmanaged<ApplicationFolderWatcher>.fromOpaque(info)
                    .takeUnretainedValue().foldersChanged()
            },
            &context,
            existing as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.5,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer))
        guard let created else { return }
        FSEventStreamSetDispatchQueue(created, queue)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return
        }
        stream = created
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private func foldersChanged() {
        InstalledApps.invalidateApplicationFolders()
    }
}
