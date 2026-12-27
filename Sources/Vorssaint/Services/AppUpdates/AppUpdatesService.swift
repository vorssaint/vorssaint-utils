// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import CoreServices

/// Finds which of the installed apps have a newer version waiting, in one
/// list, and updates the ones the person picks.
///
/// Managed apps can be updated in place or handed to the store. Other apps
/// are compared conservatively with a public online catalog and only opened,
/// leaving their own updater in control.
///
/// Nothing runs at rest. The scan happens when the person opens the list or
/// asks for it, and the background check only exists while its schedule is on.
final class AppUpdatesService: ObservableObject {
    static let shared = AppUpdatesService()

    @Published private(set) var items: [AppUpdatesSupport.Item] = []
    @Published private(set) var rules: [AppUpdatesSupport.UpdateRule] = []
    /// Latest scan, including skipped versions, so removing a rule needs no network work.
    private var allItems: [AppUpdatesSupport.Item] = []
    @Published private(set) var isChecking = false
    @Published private(set) var lastCheck: Date?
    @Published private(set) var nextCheck: Date?
    /// Rows the person ticked. New findings arrive ticked, so the common
    /// case is one click.
    @Published var selection: Set<String> = []
    /// False means package-managed apps cannot be updated from this list.
    @Published private(set) var packageManagerAvailable = false
    /// False means the online source failed, so an empty list is incomplete.
    @Published private(set) var onlineCatalogAvailable = true
    @Published private(set) var appStoreAvailable = true
    @Published private(set) var uncheckedAppNames: [String] = []
    /// Apps the catalog knows whose own version cannot be compared with it.
    /// They are named instead of listed, so nothing claims an update for them
    /// or implies they are current.
    @Published private(set) var uncomparableAppNames: [String] = []
    private var uncheckedApps = AppUpdatesSupport.ReportedApps()
    private var uncomparableApps = AppUpdatesSupport.ReportedApps()
    /// A check finished in THIS process. The time of the last check survives
    /// relaunches, but its findings do not, so nothing may claim the Mac is
    /// up to date until a scan has actually run here.
    @Published private(set) var hasCheckedThisSession = false
    @Published private(set) var lastError: String?

    private let workQueue = DispatchQueue(label: "com.vorssaint.appupdates", qos: .utility)
    private lazy var lookupSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()
    private lazy var catalogSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .useProtocolCachePolicy
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var scanGeneration = 0
    private var sourceRefreshPending = false
    private var automaticCheckPending = false
    private var knownIDs = Set<String>()
    /// The person was sent elsewhere to finish an update, so the list is
    /// about to be wrong until it is read again.
    private var pendingUpdateHandoffs = Set<UUID>()
    var updateHandoffPending: Bool {
        !pendingUpdateHandoffs.isEmpty
    }
    private var onlineCatalogCache: (loadedAt: Date, entries: [AppUpdatesSupport.CatalogEntry])?
    /// Alive only while an upgrade this service started is running, so the
    /// list refreshes itself even when no window is on screen to notice.
    private var upgradeObserver: AnyCancellable?

    private init() {
        let stamp = UserDefaults.standard.double(forKey: DefaultsKey.appUpdatesLastCheck)
        lastCheck = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        rules = AppUpdatesSupport.decodedRules(
            UserDefaults.standard.string(forKey: DefaultsKey.appUpdatesRules))
    }

    // MARK: - Lifecycle

    var frequency: AppUpdatesSupport.CheckFrequency {
        AppUpdatesSupport.CheckFrequency.sanitized(
            UserDefaults.standard.string(forKey: DefaultsKey.appUpdatesCheckFrequency))
    }

    func syncWithPreferences() {
        reloadRules()
        guard AppFeature.appUpdates.isAvailable, frequency != .off else {
            stop()
            return
        }
        installWakeObserver()
        scheduleNext()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        wakeObserver = nil
        if nextCheck != nil { nextCheck = nil }
    }

    private func installWakeObserver() {
        guard wakeObserver == nil else { return }
        // A check that came due during sleep never fires its timer; waking up
        // recomputes and catches the miss.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in
            self?.scheduleNext()
        }
    }

    private func scheduleNext() {
        guard let fireDate = AppUpdatesSupport.nextCheckDate(lastCheck: lastCheck,
                                                             frequency: frequency,
                                                             now: Date()) else { return }
        timer?.invalidate()
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            self?.check(automatic: true)
        }
        // One shot a day: a loose tolerance costs nothing and lets the system
        // group the wake-up with other work.
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        if nextCheck != fireDate { nextCheck = fireDate }
    }

    // MARK: - Checking

    /// A source switch changes the answer. Let an in-flight scan finish its
    /// read, discard that answer and immediately run once with the new choice.
    func sourceSelectionDidChange() {
        if isChecking {
            sourceRefreshPending = true
        } else {
            check()
        }
    }

    /// Scans the enabled sources. `automatic` marks the background pass,
    /// which alone can post a notification and re-arm the schedule.
    func check(automatic: Bool = false) {
        guard AppFeature.appUpdates.isAvailable else { return }
        if isChecking {
            automaticCheckPending = automaticCheckPending || automatic
            return
        }
        let preferences = AppUpdatesSupport.CheckPreferences(UserDefaults.standard)
        reloadRules(preferences.rules)
        let excludedBundleIDs = AppUpdatesSupport.excludedBundleIDs(in: rules)
        isChecking = true
        lastError = nil
        scanGeneration += 1
        let generation = scanGeneration
        let includeHomebrewApps = preferences.packages
        let includeAppStore = preferences.store
        let includeOnlineCatalog = preferences.online
        let country = Locale.current.region?.identifier
        // A restore can happen while reading receipts or waiting on a batch.
        // Let outstanding requests finish, but never start another with stale rules.
        let mayQuery = preferences.requestGuard(in: UserDefaults.standard) { AppFeature.appUpdates.isAvailable }

        workQueue.async { [weak self] in
            guard let self else { return }
            let apps = Self.scanInstalledApps(includePublisherFeeds: includeOnlineCatalog,
                                              excludedBundleIDs: excludedBundleIDs)
            let packageResult = (includeHomebrewApps || includeOnlineCatalog) && mayQuery()
                ? self.packageManagerFindings(apps: apps, includeUpdates: includeHomebrewApps, mayQuery: mayQuery)
                : PackageResult(items: [], coveredPaths: [], available: true,
                                onlineCoverageAvailable: true)
            let coveredPaths = packageResult.coveredPaths
            let storeCandidates = includeAppStore
                ? AppUpdatesSupport.appStoreCandidates(
                    apps: apps, coveredPaths: Set(packageResult.items.compactMap(\.bundlePath)))
                : []
            let onlineCandidates = includeOnlineCatalog
                && packageResult.onlineCoverageAvailable
                ? AppUpdatesSupport.onlineCatalogCandidates(apps: apps, coveredPaths: coveredPaths)
                : []
            let os = ProcessInfo.processInfo.operatingSystemVersion
            let operatingSystemVersion = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
            let group = DispatchGroup()
            var storeResult = SourceResult(items: [], available: true)
            var feedResult = SourceResult(items: [], available: true)
            var onlineResult = SourceResult(
                items: [],
                available: !includeOnlineCatalog || packageResult.onlineCoverageAvailable,
                uncheckedApps: includeOnlineCatalog && !packageResult.onlineCoverageAvailable
                    ? AppUpdatesSupport.onlineCatalogCandidates(apps: apps, coveredPaths: coveredPaths)
                    : [])

            group.enter()
            self.storeFindings(for: storeCandidates,
                               country: country,
                               mayQuery: mayQuery,
                               operatingSystemVersion: operatingSystemVersion) {
                storeResult = $0
                group.leave()
            }
            if includeOnlineCatalog, onlineResult.available {
                group.enter()
                self.publisherFindings(for: onlineCandidates,
                                       mayQuery: mayQuery,
                                       operatingSystemVersion: operatingSystemVersion) {
                    feedResult = $0
                    group.leave()
                }
                group.enter()
                self.onlineCatalogFindings(for: onlineCandidates,
                                           mayQuery: mayQuery,
                                           operatingSystemVersion: operatingSystemVersion,
                                           forceRefresh: !automatic) {
                    onlineResult = $0
                    group.leave()
                }
            }
            group.notify(queue: self.workQueue) {
                let resolvedFeed = feedResult.resolvingCatalogFallback(
                    answeredBy: onlineResult, candidates: onlineCandidates)
                let unchecked = storeResult.uncheckedApps + resolvedFeed.uncheckedApps + onlineResult.uncheckedApps
                let uncheckedApps = AppUpdatesSupport.ReportedApps(unchecked, checkedPaths: resolvedFeed.checkedPaths)
                let uncomparableApps = AppUpdatesSupport.ReportedApps(onlineResult.uncomparableApps,
                                                                      checkedPaths: resolvedFeed.checkedPaths)
                DispatchQueue.main.async {
                    guard generation == self.scanGeneration else { return }
                    if !mayQuery() { self.sourceRefreshPending = true }
                    self.finishCheck(items: AppUpdatesSupport.merged(packageResult.items,
                                                                     storeResult.items,
                                                                     resolvedFeed.items,
                                                                     onlineResult.items.filter {
                                                                         !resolvedFeed.checkedPaths.contains($0.bundlePath ?? "")
                                                                     }),
                                     packageManagerAvailable: packageResult.available,
                                     onlineCatalogAvailable: onlineResult.available && resolvedFeed.available,
                                     appStoreAvailable: storeResult.available,
                                     uncheckedAppNames: AppUpdatesSupport.uncheckedAppNames(
                                        unchecked, checkedPaths: resolvedFeed.checkedPaths),
                                     uncomparableAppNames: onlineResult.uncomparableAppNames(coveredBy: resolvedFeed),
                                     uncheckedApps: uncheckedApps, uncomparableApps: uncomparableApps,
                                     automatic: automatic)
                }
            }
        }
    }

    private func finishCheck(items scannedItems: [AppUpdatesSupport.Item],
                             packageManagerAvailable available: Bool,
                             onlineCatalogAvailable catalogAvailable: Bool,
                             appStoreAvailable storeAvailable: Bool,
                             uncheckedAppNames: [String],
                             uncomparableAppNames: [String],
                             uncheckedApps: AppUpdatesSupport.ReportedApps,
                             uncomparableApps: AppUpdatesSupport.ReportedApps,
                             automatic: Bool) {
        // The feature can be switched off in the hub while a scan is in
        // flight; its findings belong to a surface that no longer exists.
        guard AppFeature.appUpdates.isAvailable else {
            isChecking = false
            sourceRefreshPending = false
            automaticCheckPending = false
            return
        }
        let shouldFinishAutomatically = automatic || automaticCheckPending
        automaticCheckPending = false
        if sourceRefreshPending {
            sourceRefreshPending = false
            isChecking = false
            check(automatic: shouldFinishAutomatically)
            return
        }
        allItems = scannedItems
        let newItems = AppUpdatesSupport.visibleItems(scannedItems, rules: rules)
        // What was already announced survives relaunches, unlike knownIDs:
        // otherwise the first background check of every launch would speak up
        // about the same pending update again. Findings that are gone drop out,
        // so an app updating again later is announced again.
        var announced = Self.announcedIDs().intersection(newItems.map(\.id))
        let fresh = newItems.filter { !announced.contains($0.id) }
        selection = AppUpdatesSupport.reconciledSelection(previous: selection,
                                                          knownIDs: knownIDs,
                                                          items: newItems)
        knownIDs = Set(newItems.map(\.id))
        items = newItems
        packageManagerAvailable = available
        onlineCatalogAvailable = catalogAvailable
        appStoreAvailable = storeAvailable
        self.uncheckedAppNames = uncheckedAppNames
        self.uncomparableAppNames = uncomparableAppNames
        self.uncheckedApps = uncheckedApps
        self.uncomparableApps = uncomparableApps
        hasCheckedThisSession = true
        isChecking = false
        let now = Date()
        lastCheck = now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: DefaultsKey.appUpdatesLastCheck)
        UserDefaults.standard.set(newItems.count, forKey: DefaultsKey.appUpdatesLastCount)
        if shouldFinishAutomatically {
            if notifyIfWanted(freshCount: fresh.count, total: newItems.count) {
                announced = Set(newItems.map(\.id))
            }
            scheduleNext()
        }
        Self.saveAnnouncedIDs(announced)
    }

    /// Only the background pass speaks up, and only about apps the person has
    /// not been told about yet, so a Mac with one stubborn pending update
    /// stays quiet after the first notice. True when a notice went out.
    private func notifyIfWanted(freshCount: Int, total: Int) -> Bool {
        guard freshCount > 0,
              UserDefaults.standard.bool(forKey: DefaultsKey.appUpdatesNotify) else { return false }
        let strings = FeatureStrings.appUpdates(L10n.shared.language)
        let body = total == 1
            ? strings.notificationBodyOne
            : String(format: strings.notificationBodyFormat, "\(total)")
        Notifier.post(title: strings.pageTitle, body: body)
        return true
    }

    private static func announcedIDs() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: DefaultsKey.appUpdatesNotifiedIDs) ?? [])
    }

    private static func saveAnnouncedIDs(_ ids: Set<String>) {
        UserDefaults.standard.set(ids.sorted(), forKey: DefaultsKey.appUpdatesNotifiedIDs)
    }

    // MARK: - Package manager source

    private struct PackageResult {
        let items: [AppUpdatesSupport.Item]
        let coveredPaths: Set<String>
        let available: Bool
        let onlineCoverageAvailable: Bool
    }

    private func packageManagerFindings(apps: [AppUpdatesSupport.InstalledApp],
                                        includeUpdates: Bool, mayQuery: () -> Bool) -> PackageResult {
        guard let brewPath = HomebrewCommandBuilder.candidatePaths.first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else {
            return PackageResult(items: [], coveredPaths: [], available: !includeUpdates,
                                 onlineCoverageAvailable: true)
        }
        let installedOutput = Self.runCommand(HomebrewCommandBuilder.installed(brewPath: brewPath),
                                              environment: HomebrewEnvironment.forBrew)
        let records = installedOutput.status == 0
            ? (try? HomebrewParser.parseInstalledCaskRecords(installedOutput.output)) ?? []
            : []
        let inventory = AppUpdatesSupport.PackageInventory(installed: records, apps: apps)
        let coveredPaths = inventory.coveredPaths
        guard includeUpdates, mayQuery() else {
            return PackageResult(items: [], coveredPaths: coveredPaths, available: true,
                                 onlineCoverageAvailable: installedOutput.status == 0)
        }
        let outdatedOutput = Self.runCommand(
            HomebrewCommandBuilder.outdatedCasksIncludingSelfUpdating(brewPath: brewPath),
            environment: HomebrewEnvironment.forBrew)
        guard installedOutput.status == 0, outdatedOutput.status == 0 else {
            let failure = [outdatedOutput, installedOutput].first { $0.status != 0 }
            let message = failure.map { HomebrewProgressParser.visibleError(from: $0.output) } ?? ""
            DispatchQueue.main.async { [weak self] in
                self?.lastError = message.isEmpty ? nil : message
            }
            return PackageResult(items: [], coveredPaths: coveredPaths, available: true,
                                 onlineCoverageAvailable: installedOutput.status == 0)
        }
        let updates = (try? HomebrewParser.parseOutdatedCommandOutput(outdatedOutput.output)) ?? [:]
        let items = inventory.updates(outdated: Array(updates.values), ignoredTokens: Self.ownPackageTokens)
        return PackageResult(items: items, coveredPaths: coveredPaths, available: true,
                             onlineCoverageAvailable: true)
    }

    // MARK: - App Store source

    private func storeFindings(for candidates: [AppUpdatesSupport.InstalledApp],
                               country: String?,
                               mayQuery: @escaping () -> Bool,
                               operatingSystemVersion: String,
                               completion: @escaping (SourceResult) -> Void) {
        storeEntries(for: candidates, country: country, preferStoreIDs: true, mayQuery: mayQuery) { entries in
            let missing = candidates.filter { entries[$0.bundleID] == nil && $0.storeID != nil }
            self.storeEntries(for: missing, country: country, preferStoreIDs: false, mayQuery: mayQuery) { fallback in
                let merged = entries.merging(fallback) { first, _ in first }
                completion(SourceResult(
                    items: AppUpdatesSupport.appStoreUpdates(apps: candidates,
                                                            storeVersions: merged,
                                                            operatingSystemVersion: operatingSystemVersion),
                    available: AppUpdatesSupport.hasStoreCoverage(bundleIDs: candidates.map(\.bundleID),
                                                                 entries: merged),
                    uncheckedApps: candidates.filter { merged[$0.bundleID] == nil }))
            }
        }
    }

    private func storeEntries(for candidates: [AppUpdatesSupport.InstalledApp],
                              country: String?, preferStoreIDs: Bool,
                              mayQuery: () -> Bool,
                              completion: @escaping ([String: AppUpdatesSupport.StoreEntry]) -> Void) {
        guard !candidates.isEmpty else {
            completion([:])
            return
        }
        let groups = Dictionary(grouping: candidates) { preferStoreIDs && $0.storeID != nil }
        var merged: [String: AppUpdatesSupport.StoreEntry] = [:]
        let group = DispatchGroup()
        let lock = NSLock()

        for (useIDs, apps) in groups {
            for start in stride(from: 0, to: apps.count, by: AppUpdatesSupport.storeLookupBatchSize) {
                let batch = Array(apps[start..<min(start + AppUpdatesSupport.storeLookupBatchSize, apps.count)])
                let lookup = useIDs
                    ? AppUpdatesSupport.storeIDLookupURL(ids: batch.compactMap(\.storeID), country: country)
                    : AppUpdatesSupport.storeLookupURL(bundleIDs: batch.map(\.bundleID), country: country)
                guard let url = lookup else { continue }
                guard mayQuery() else { break }
                group.enter()
                lookupSession.dataTask(with: url) { data, response, error in
                    defer { group.leave() }
                    let body = error == nil ? data : nil
                    let statusCode = (response as? HTTPURLResponse)?.statusCode
                    let entries = useIDs
                        ? AppUpdatesSupport.storeMetadataResponse(body, statusCode: statusCode)
                        : AppUpdatesSupport.storeLookupResponse(body, statusCode: statusCode)
                    lock.lock()
                    merged.merge(entries) { _, new in new }
                    lock.unlock()
                }.resume()
            }
        }

        group.notify(queue: workQueue) { completion(merged) }
    }

    // MARK: - Online catalog source

    private struct SourceResult {
        let items: [AppUpdatesSupport.Item]
        let available: Bool
        var checkedPaths: Set<String> = []
        var uncheckedApps: [AppUpdatesSupport.InstalledApp] = []
        var catalogFallbackPaths: Set<String> = []
        var uncomparableApps: [AppUpdatesSupport.InstalledApp] = []

        /// A catalog match whose version cannot be compared still answers for
        /// a missing feed; that app is named for its version instead.
        var answeredPaths: Set<String> { checkedPaths.union(uncomparableApps.map(\.path)) }

        func resolvingCatalogFallback(checkedPaths catalogPaths: Set<String>,
                                      candidates: [AppUpdatesSupport.InstalledApp]) -> SourceResult {
            let missing = catalogFallbackPaths.subtracting(catalogPaths)
            return SourceResult(items: items, available: available && missing.isEmpty,
                                checkedPaths: checkedPaths,
                                uncheckedApps: uncheckedApps + candidates.filter { missing.contains($0.path) })
        }

        /// The feeds, with a missing one answered by whatever the catalog
        /// found for that app, compared or only named.
        func resolvingCatalogFallback(answeredBy catalog: SourceResult,
                                      candidates: [AppUpdatesSupport.InstalledApp]) -> SourceResult {
            resolvingCatalogFallback(checkedPaths: catalog.answeredPaths, candidates: candidates)
        }

        /// The catalog's uncompared apps, less those their own feed compared.
        func uncomparableAppNames(coveredBy feeds: SourceResult) -> [String] {
            AppUpdatesSupport.uncheckedAppNames(uncomparableApps, checkedPaths: feeds.checkedPaths)
        }
    }

    private static let onlineCatalogCacheLifetime: TimeInterval = 60 * 60

    private func publisherFindings(for candidates: [AppUpdatesSupport.InstalledApp],
                                   mayQuery: @escaping () -> Bool = { true },
                                   operatingSystemVersion: String,
                                   completion: @escaping (SourceResult) -> Void) {
        var grouped: [AppUpdateFeedSupport.Feed: [AppUpdatesSupport.InstalledApp]] = [:]
        for app in candidates {
            if let feed = app.updateFeed { grouped[feed, default: []].append(app) }
        }
        let feeds = Array(grouped)
        var items: [AppUpdatesSupport.Item] = []
        var checkedPaths = Set<String>()
        var uncheckedPaths = Set<String>()
        var catalogFallbackPaths = Set<String>()
        var complete = true
        let deadline = Date().addingTimeInterval(60)
        var kernelBytes = [CChar](repeating: 0, count: 256)
        var kernelSize = kernelBytes.count
        let kernelVersion = sysctlbyname("kern.osrelease", &kernelBytes, &kernelSize, nil, 0) == 0
            ? String(cString: kernelBytes) : ""
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif

        // Four at a time, coalesced by URL, with a ceiling for the whole pass.
        // All accumulated results are confined to workQueue.
        func checkBatch(_ start: Int) {
            guard start < feeds.count, Date() < deadline, mayQuery() else {
                // A feed the deadline cut off was not checked, so keep its apps named.
                uncheckedPaths.formUnion(feeds[start...].flatMap { $0.value.map(\.path) })
                completion(SourceResult(items: items, available: complete && start >= feeds.count,
                                        checkedPaths: checkedPaths,
                                        uncheckedApps: candidates.filter {
                                            uncheckedPaths.contains($0.path)
                                        }, catalogFallbackPaths: catalogFallbackPaths))
                return
            }
            let end = min(start + 4, feeds.count)
            let group = DispatchGroup()
            for (feed, apps) in feeds[start..<end] {
                guard mayQuery() else { break }
                group.enter()
                AppUpdateFeedLoader.load(feed.url) { loadResult in
                    self.workQueue.async {
                        defer { group.leave() }
                        let findings = AppUpdateFeedSupport.findings(
                            loadResult: loadResult, format: feed.format, apps: apps,
                            operatingSystemVersion: operatingSystemVersion,
                            kernelVersion: kernelVersion, architecture: architecture)
                        items.append(contentsOf: findings.items)
                        checkedPaths.formUnion(findings.checkedPaths)
                        uncheckedPaths.formUnion(findings.uncheckedPaths)
                        catalogFallbackPaths.formUnion(findings.catalogFallbackPaths)
                        complete = complete && findings.complete
                    }
                }
            }
            group.notify(queue: self.workQueue) { checkBatch(end) }
        }
        checkBatch(0)
    }

    private func onlineCatalogFindings(for candidates: [AppUpdatesSupport.InstalledApp],
                                       mayQuery: @escaping () -> Bool = { true },
                                       operatingSystemVersion: String,
                                       forceRefresh: Bool,
                                       completion: @escaping (SourceResult) -> Void) {
        guard !candidates.isEmpty, mayQuery() else {
            completion(SourceResult(items: [], available: true))
            return
        }

        let now = Date()
        if !forceRefresh, let cache = onlineCatalogCache {
            let age = now.timeIntervalSince(cache.loadedAt)
            if age >= 0, age < Self.onlineCatalogCacheLifetime {
                completion(onlineResult(candidates: candidates,
                                        catalog: cache.entries,
                                        operatingSystemVersion: operatingSystemVersion))
                return
            }
        }

        var request = URLRequest(url: AppUpdatesSupport.onlineCatalogURL)
        if forceRefresh { request.cachePolicy = .reloadIgnoringLocalCacheData }
        catalogSession.dataTask(with: request) { [weak self] data, response, _ in
            guard let self else { return }
            let statusCode = (response as? HTTPURLResponse)?.statusCode
            self.workQueue.async {
                guard mayQuery(), let entries = AppUpdatesSupport.parseOnlineCatalogResponse(
                    data, statusCode: statusCode) else {
                    completion(SourceResult(items: [], available: false, uncheckedApps: candidates))
                    return
                }
                self.onlineCatalogCache = (Date(), entries)
                completion(self.onlineResult(candidates: candidates,
                                             catalog: entries,
                                             operatingSystemVersion: operatingSystemVersion))
            }
        }.resume()
    }

    private func onlineResult(candidates: [AppUpdatesSupport.InstalledApp],
                              catalog: [AppUpdatesSupport.CatalogEntry],
                              operatingSystemVersion: String) -> SourceResult {
        let findings = AppUpdatesSupport.onlineCatalogFindings(
            apps: candidates, catalog: catalog,
            operatingSystemVersion: operatingSystemVersion,
            ignoredTokens: Self.ownPackageTokens)
        return SourceResult(items: findings.items, available: true,
                            checkedPaths: findings.checkedPaths,
                            uncomparableApps: findings.uncomparableApps)
    }

    // MARK: - Update rules

    func skipVersion(_ item: AppUpdatesSupport.Item) {
        guard !AppUpdatesSupport.isUncomparable(item.latestVersion) else { return }
        setRule(for: item, version: item.latestVersion)
    }

    func excludeApp(_ item: AppUpdatesSupport.Item) {
        setRule(for: item, version: nil)
    }

    /// Excludes an app straight from its bundle, so one that is not in the list
    /// (up to date, or never matched by a source) can still be left out.
    func addExclusion(appAt url: URL) {
        guard !isChecking,
              let app = Self.scannedApp(at: url, includePublisherFeeds: false) else { return }
        storeRule(bundleID: app.bundleID, name: app.name, version: nil)
    }

    private func setRule(for item: AppUpdatesSupport.Item, version: String?) {
        guard !isChecking, let bundleID = item.bundleID, items.contains(item) else { return }
        storeRule(bundleID: bundleID, name: item.name, version: version)
    }

    private func storeRule(bundleID: String, name: String, version: String?) {
        // Same shape `decodedRules` accepts, so a rule saved now survives a reload.
        guard !bundleID.isEmpty, bundleID.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !bundleID.contains("/"),
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let rule = AppUpdatesSupport.UpdateRule(bundleID: bundleID, name: name, version: version)
        saveRules(rules.filter { $0.bundleID != bundleID } + [rule])
    }

    func removeRule(_ rule: AppUpdatesSupport.UpdateRule) {
        guard !isChecking, rules.contains(rule) else { return }
        saveRules(rules.filter { $0.id != rule.id })
        // An excluded app was not queried in later scans. Do not invent a current
        // result or launch a full scan just to remove its rule; Check now remains available.
        if rule.version == nil { hasCheckedThisSession = false }
    }

    private func saveRules(_ newRules: [AppUpdatesSupport.UpdateRule]) {
        guard let raw = AppUpdatesSupport.encodedRules(newRules) else { return }
        rules = newRules
        UserDefaults.standard.set(raw, forKey: DefaultsKey.appUpdatesRules)
        applyRules()
    }

    /// Settings restore and reset use the same preference as the panel.
    private func reloadRules(_ raw: String? = UserDefaults.standard.string(forKey: DefaultsKey.appUpdatesRules)) {
        let restored = AppUpdatesSupport.decodedRules(raw)
        guard restored != rules else { return }
        rules = restored
        hasCheckedThisSession = false
        if isChecking { sourceRefreshPending = true }
        applyRules()
    }

    private func applyRules() {
        let excluded = AppUpdatesSupport.excludedBundleIDs(in: rules)
        if !excluded.isEmpty {
            uncheckedAppNames = uncheckedApps.visible(uncheckedAppNames, excluding: excluded)
            uncomparableAppNames = uncomparableApps.visible(uncomparableAppNames, excluding: excluded)
        }
        let visible = AppUpdatesSupport.visibleItems(allItems, rules: rules)
        selection = AppUpdatesSupport.reconciledSelection(previous: selection,
                                                          knownIDs: knownIDs, items: visible)
        knownIDs = Set(visible.map(\.id))
        items = visible
        UserDefaults.standard.set(visible.count, forKey: DefaultsKey.appUpdatesLastCount)
        Self.saveAnnouncedIDs(Self.announcedIDs().intersection(knownIDs))
    }

    // MARK: - Acting on the list

    var selectedCount: Int { selection.count }
    var selectableCount: Int { items.filter(\.isSelectable).count }

    func selectAll() {
        selection = Set(items.filter(\.isSelectable).map(\.id))
    }

    func selectNone() {
        selection = []
    }

    func toggle(_ item: AppUpdatesSupport.Item) {
        guard item.isSelectable, items.contains(item) else { return }
        if selection.contains(item.id) {
            selection.remove(item.id)
        } else {
            selection.insert(item.id)
        }
    }

    /// Updates what the person ticked: the package manager installs its share
    /// in one command, and the store apps hand off to the App Store, which is
    /// as far as any app can go there.
    func updateSelected() {
        let tokens = AppUpdatesSupport.tokens(in: items, selection: selection)
        if !tokens.isEmpty {
            startUpgrade(tokens)
        }
        if let page = AppUpdatesSupport.singleStorePage(in: items, selection: selection),
           let url = URL(string: page) {
            handOff(url)
        } else if AppUpdatesSupport.hasStoreSelection(in: items, selection: selection) {
            openAppStoreUpdates()
        }
    }

    func update(_ item: AppUpdatesSupport.Item) {
        guard items.contains(item) else { return }
        switch item.source {
        case .packageManager:
            guard let token = item.token else { return }
            startUpgrade([token])
        case .appStore:
            if let page = item.storePage, let url = URL(string: page) {
                handOff(url)
            } else {
                openAppStoreUpdates()
            }
        case .onlineCatalog:
            guard let path = item.bundlePath else { return }
            handOff(URL(fileURLWithPath: path))
        }
    }

    func openAppStoreUpdates() {
        guard let url = URL(string: "macappstore://showUpdatesPage") else { return }
        handOff(url)
    }

    /// The destination installs its own update, so open it and tell the truth
    /// again the moment the person is back. Opening runs off the main thread,
    /// since launching a large app can take a while.
    private func handOff(_ url: URL) {
        let request = UUID()
        pendingUpdateHandoffs.insert(request)
        NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { self?.pendingUpdateHandoffs.remove(request) }
        }
    }

    /// Watches the upgrade to its end and re-reads the list, so a row leaves
    /// on its own instead of waiting for someone to press Check now. The
    /// observer lives only for that one operation.
    private func startUpgrade(_ tokens: [String]) {
        upgradeObserver = HomebrewManager.shared.$operationStatus
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let status, status.result != .running else { return }
                self?.upgradeObserver = nil
                guard status.result == .succeeded else { return }
                self?.check()
            }
        HomebrewManager.shared.upgradeCasks(tokens)
    }

    func reveal(_ item: AppUpdatesSupport.Item) {
        guard let path = item.bundlePath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// After a package upgrade finishes the list is stale, so it re-checks
    /// without touching the schedule.
    func refreshAfterUpgrade() {
        check()
    }

    /// What a surface calls when it appears. It scans again when the answer
    /// could have changed behind the app's back: nothing read yet in this
    /// process, an update just finished elsewhere, or the last answer is
    /// simply old. Otherwise reopening the panel costs nothing.
    func checkIfNeeded() {
        reloadRules()
        guard AppUpdatesSupport.shouldRecheck(hasCheckedThisSession: hasCheckedThisSession,
                                              handoffPending: updateHandoffPending,
                                              lastCheck: lastCheck,
                                              now: Date()) else { return }
        check()
    }

    /// Called when the app comes back to the front. Returning from an updater
    /// is the moment the list is most likely to be stale, and the window the
    /// person left behind is buried because this app has no Dock icon.
    func applicationBecameActive() {
        guard updateHandoffPending else { return }
        checkIfNeeded()
    }

    /// True while the app should reopen the window the update hand-off left
    /// behind. Reading it clears the flag, so the window is restored once.
    func consumeUpdateHandoffReturn() -> Bool {
        guard updateHandoffPending else { return false }
        pendingUpdateHandoffs.removeAll()
        return true
    }

    // MARK: - Scanning the Applications folders

    /// Reads the normal Applications folders plus shallow app results from
    /// Spotlight in the user's home, all off the main thread.
    private static func scanInstalledApps(includePublisherFeeds: Bool,
                                          excludedBundleIDs: Set<String>) -> [AppUpdatesSupport.InstalledApp] {
        InstalledApps.applicationScanPaths(
            folderPaths: folderApplicationPaths(),
            spotlightPaths: spotlightApplicationPaths(),
            homeDirectory: NSHomeDirectory()
        ).compactMap {
            scannedApp(at: URL(fileURLWithPath: $0), includePublisherFeeds: includePublisherFeeds,
                       excludedBundleIDs: excludedBundleIDs)
        }
    }

    private static func folderApplicationPaths() -> [String] {
        let fm = FileManager.default
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Applications",
                                                                          isDirectory: true),
        ]
        var paths: [String] = []
        for root in roots where fm.fileExists(atPath: root.path) {
            guard let enumerator = fm.enumerator(at: root,
                                                 includingPropertiesForKeys: [.isDirectoryKey],
                                                 options: [.skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator {
                guard url.pathExtension == "app" else { continue }
                paths.append(url.path)
            }
        }
        return paths
    }

    private static func spotlightApplicationPaths() -> [String] {
        let command = HomebrewCommand(
            executable: "/usr/bin/mdfind",
            arguments: ["-onlyin", NSHomeDirectory(),
                        "kMDItemContentType == 'com.apple.application-bundle'"])
        let result = runCommand(command)
        guard result.status == 0 else { return [] }
        return result.output.split(separator: "\n").map(String.init)
    }

    private static func scannedApp(at url: URL, includePublisherFeeds: Bool,
                                   excludedBundleIDs: Set<String> = []) -> AppUpdatesSupport.InstalledApp? {
        let infoURL = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any] else { return nil }
        guard let bundleID = plist["CFBundleIdentifier"] as? String,
              !isOwnBundle(bundleID) else { return nil }
        let version = (plist["CFBundleShortVersionString"] as? String)
            ?? (plist["CFBundleVersion"] as? String) ?? ""
        var name = url.deletingPathExtension().lastPathComponent
        if let display = plist["CFBundleDisplayName"] as? String, !display.isEmpty {
            name = display
        }
        // A store purchase always carries its receipt inside the bundle; it
        // is the only reliable marker macOS gives.
        let hasReceipt = FileManager.default.fileExists(
            atPath: url.appendingPathComponent("Contents/_MASReceipt/receipt").path)
        // Keep the local match without looking up store metadata or reading update feeds.
        if excludedBundleIDs.contains(bundleID) {
            return AppUpdatesSupport.InstalledApp(name: name, bundleID: bundleID, path: url.standardizedFileURL.path,
                                                  version: version, isFromAppStore: hasReceipt, isExcluded: true)
        }
        let metadata = hasReceipt ? MDItemCreate(nil, url.path as CFString) : nil
        let storeID = metadata.flatMap {
            MDItemCopyAttribute($0, "kMDItemAppStoreAdamID" as CFString) as? NSNumber
        }.map(\.stringValue)
        var updateFeed: AppUpdateFeedSupport.Feed?
        if includePublisherFeeds, !hasReceipt {
            let configurationURL = url.appendingPathComponent("Contents/Resources/app-update.yml")
            let configurationSize = (try? configurationURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
            let configuration = configurationSize.map { $0 <= 64 * 1_024 } == true
                ? (try? String(contentsOf: configurationURL, encoding: .utf8)) : nil
            updateFeed = AppUpdateFeedSupport.feed(info: plist, configuration: configuration)
        }
        // Positron keeps its own release beside its code, not in its bundle.
        let productURL = url.appendingPathComponent("Contents/Resources/app/product.json")
        let productSize = (try? productURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        let productFile = productSize.map { $0 <= 256 * 1_024 } == true ? (try? Data(contentsOf: productURL)) : nil
        let product = AppUpdatesSupport.productRelease(productFile)
        return AppUpdatesSupport.InstalledApp(name: name,
                                              bundleID: bundleID,
                                              path: url.standardizedFileURL.path,
                                              version: product?.version ?? version,
                                              isFromAppStore: hasReceipt,
                                              buildVersion: product?.build ?? plist["CFBundleVersion"] as? String ?? "",
                                              storeID: storeID,
                                              updateFeed: updateFeed)
    }

    /// This app never lists itself: it has its own updater, and letting the
    /// package manager replace a running bundle is exactly what that updater
    /// exists to do safely.
    private static func isOwnBundle(_ bundleID: String) -> Bool {
        bundleID == Bundle.main.bundleIdentifier || bundleID.hasPrefix("com.vorssaint")
    }

    private static let ownPackageTokens: Set<String> = ["vorssaint", "vorssaint@beta", "vorssaint-beta"]

    /// The package manager refreshes its own catalog on the way, which can sit
    /// on a slow network. A ceiling keeps a stalled command from leaving the
    /// check spinning for the rest of the session; the next check simply tries
    /// again.
    private static let commandTimeout: TimeInterval = 120
    private static let commandOutputLimit = 32 * 1_024 * 1_024

    private static func runCommand(_ command: HomebrewCommand,
                                   environment: [String: String]? = nil) -> (status: Int32, output: String) {
        let result = BoundedProcessRunner.run(command.executable, command.arguments,
                                              timeout: commandTimeout,
                                              maxOutputBytes: commandOutputLimit,
                                              environment: environment)
        return (result.status, String(decoding: result.output, as: UTF8.self))
    }
}
