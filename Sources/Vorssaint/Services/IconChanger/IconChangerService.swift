// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreServices
import Foundation

/// Applies custom icons to `.app` bundles via `NSWorkspace.setIcon` (preserving code
/// signatures), keeps private copies + companion bundles in sync, flushes Dock/LS
/// caches, and reapplies icons automatically after app updates.
final class IconChangerService: ObservableObject {
    typealias Support = IconChangerSupport
    static let shared = IconChangerService()

    struct Notice: Equatable {
        enum Kind { case info, warning, error }
        let id = UUID()
        let kind: Kind
        let message: String
        var relaunchRuleID: UUID? = nil
    }

    @Published private(set) var rules: [Support.IconRule] = []
    @Published private(set) var statuses: [UUID: Support.RuleStatus] = [:]
    @Published private(set) var isWorking = false
    @Published private(set) var lastNotice: Notice?

    private static let lsregisterPath =
        "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    private let workQueue = DispatchQueue(label: "com.vorssaint.utils.icon-changer", qos: .utility)
    private var activeWorkCount = 0
    private var fsStream: FSEventStreamRef?
    private var watchedPaths: [String] = []
    private var observers: [NSObjectProtocol] = []
    private var periodicTimer: Timer?
    /// `nil` key coalesces bulk verification (wake / dropped FSEvents); rule IDs coalesce per-app writes.
    private var pendingChecks: [UUID?: DispatchWorkItem] = [:]
    private var recentlyWrittenAt: [UUID: TimeInterval] = [:]
    private var lastAutoDockRefreshAt: TimeInterval = 0
    private var previewCache: [String: NSImage] = [:]
    /// Accessed exclusively on `workQueue` so steady-state checks skip PNG decoding.
    private var scaleCheckedFiles: Set<String> = []

    private init() {
        rules = Support.decodeRules(UserDefaults.standard.string(forKey: DefaultsKey.iconChangerRules))
    }

    private var strings: IconChangerStrings { FeatureStrings.iconChanger(L10n.shared.language) }
    private var shouldRefreshDock: Bool { UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerRefreshDock) }
    private var shouldWatch: Bool {
        AppFeature.iconChanger.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerAutoReapply) && !rules.isEmpty
    }

    static var iconStorageDirectory: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("IconChanger", isDirectory: true)
    }

    func cachedPreviewImage(for rule: Support.IconRule) -> NSImage? {
        if let cached = previewCache[rule.iconFileName] { return cached }
        guard let url = Self.iconStorageDirectory?.appendingPathComponent(rule.iconFileName, isDirectory: false),
              let image = NSImage(contentsOf: url) else { return nil }
        let thumb = Support.thumbnailImage(from: image)
        previewCache[rule.iconFileName] = thumb
        return thumb
    }

    private func beginWork() {
        activeWorkCount += 1
        if !isWorking { isWorking = true }
    }

    private func endWork() {
        activeWorkCount = max(0, activeWorkCount - 1)
        if activeWorkCount == 0 && isWorking { isWorking = false }
    }

    // MARK: - Lifecycle & watchers

    func syncWithPreferences() { updateWatchers(verifyIfActive: true) }

    private func updateWatchers(verifyIfActive: Bool = false) {
        precondition(Thread.isMainThread)
        if shouldWatch {
            startWatching()
            if verifyIfActive { verifyAllRules(force: false, notifyUser: false) }
        } else {
            stopWatching()
        }
    }

    private func startWatching() {
        refreshFSEventStream()
        if observers.isEmpty {
            let nc = NSWorkspace.shared.notificationCenter
            observers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map {
                nc.addObserver(forName: $0, object: nil, queue: .main) { [weak self] in self?.handleAppLifecycle($0) }
            } + [
                nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.scheduleVerification(for: nil, delay: 3.0)
                },
            ]
        }
        if periodicTimer == nil {
            let timer = Timer(timeInterval: 900, repeats: true) { [weak self] _ in
                self?.verifyAllRules(force: false, notifyUser: false)
            }
            timer.tolerance = 180
            RunLoop.main.add(timer, forMode: .common)
            periodicTimer = timer
        }
    }

    private func stopWatching() {
        stopFSEventStream()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        periodicTimer?.invalidate()
        periodicTimer = nil
        pendingChecks.values.forEach { $0.cancel() }
        pendingChecks.removeAll()
    }

    private func refreshFSEventStream() {
        let desired = Support.watchedParentDirectories(for: rules)
        if desired == watchedPaths, fsStream != nil { return }
        stopFSEventStream()
        guard !desired.isEmpty else { return }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
        )
        let callback: FSEventStreamCallback = { stream, _, count, paths, eventFlags, _ in
            let service = IconChangerService.shared
            guard stream == service.fsStream,
                  let cfPaths = unsafeBitCast(paths, to: NSArray.self) as? [String], cfPaths.count == count else { return }
            let dropped = FSEventStreamEventFlags(
                kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
                    | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagEventIdsWrapped
            )
            let now = ProcessInfo.processInfo.systemUptime
            var matchedIDs = Set<UUID>()
            for i in 0..<count {
                if eventFlags[i] & dropped != 0 { service.scheduleVerification(for: nil, delay: 2.5); return }
                for rule in Support.matchingRules(forEventPath: cfPaths[i], rules: service.rules)
                    where !service.isRecentlyWritten(rule.id, now: now) { matchedIDs.insert(rule.id) }
            }
            matchedIDs.forEach { service.scheduleVerification(for: $0) }
        }

        guard let created = FSEventStreamCreate(
            nil, callback, nil, desired as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags
        ) else { return }
        FSEventStreamSetDispatchQueue(created, .main)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created); FSEventStreamRelease(created); return
        }
        fsStream = created
        watchedPaths = desired
    }

    private func stopFSEventStream() {
        guard let stream = fsStream else { return }
        FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream)
        fsStream = nil
        watchedPaths = []
    }

    private func isRecentlyWritten(_ id: UUID, now: TimeInterval) -> Bool {
        now - (recentlyWrittenAt[id] ?? -10) < 4.0
    }

    private func handleAppLifecycle(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let bundleID = app.bundleIdentifier, bundlePath = app.bundleURL?.standardizedFileURL.path
        let now = ProcessInfo.processInfo.systemUptime
        for rule in rules where !isRecentlyWritten(rule.id, now: now) {
            if (bundleID != nil && rule.bundleID == bundleID)
                || (bundlePath != nil && rule.allPaths.contains { Support.normalizedPath($0) == bundlePath }) {
                scheduleVerification(for: rule.id)
            }
        }
    }

    private func scheduleVerification(for ruleID: UUID?, delay: TimeInterval = 2.5) {
        pendingChecks[ruleID]?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.pendingChecks.removeValue(forKey: ruleID)
            if let ruleID { self?.verifyRule(id: ruleID, force: false) }
            else { self?.verifyAllRules(force: false, notifyUser: false) }
        }
        pendingChecks[ruleID] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    // MARK: - User Actions

    func clearNotice() { lastNotice = nil }
    func reportNotice(kind: Notice.Kind, message: String) { lastNotice = Notice(kind: kind, message: message) }

    func refreshStatuses() {
        let snapshot = rules, storageDir = Self.iconStorageDirectory
        workQueue.async { [weak self] in
            let next = snapshot.map { ($0.id, $0.iconFileName, Self.inspectStatus(of: $0, storageDir: storageDir)) }
            DispatchQueue.main.async {
                guard let self else { return }
                let currentByID = Dictionary(uniqueKeysWithValues: self.rules.map { ($0.id, $0.iconFileName) })
                for (id, fileName, status) in next where currentByID[id] == fileName {
                    self.statuses[id] = status
                }
            }
        }
    }

    func applyCustomIcon(imageURL: URL, toAppAt appURL: URL, roundCorners: Bool) {
        applyCustomIcon(loadImage: { Support.loadSourceImage(from: imageURL) }, toAppAt: appURL, roundCorners: roundCorners)
    }

    func applyCustomIcon(nsImage: NSImage, toAppAt appURL: URL, roundCorners: Bool) {
        applyCustomIcon(loadImage: { nsImage }, toAppAt: appURL, roundCorners: roundCorners)
    }

    private func applyCustomIcon(loadImage: @escaping () -> NSImage?, toAppAt appURL: URL, roundCorners: Bool) {
        precondition(Thread.isMainThread)
        let strings = self.strings
        let metadata: Support.BundleMetadata
        switch Support.validateAppBundle(at: appURL) {
        case .success(let value): metadata = value
        case .failure(.systemProtected): reportNotice(kind: .warning, message: strings.errorSystemApp); return
        case .failure(.notAnApp): reportNotice(kind: .error, message: strings.errorNotAnApp); return
        }

        let existing = Support.findExistingRuleIndex(in: rules, bundleID: metadata.bundleID, appPath: metadata.appPath).map { rules[$0] }
        let ruleID = existing?.id ?? UUID()
        let newIconFileName = "\(ruleID.uuidString)-\(UUID().uuidString.prefix(8)).png"
        let oldIconFileName = existing?.iconFileName
        let storageDir = Self.iconStorageDirectory, refreshDock = shouldRefreshDock
        let running = Self.runningApps(bundleID: metadata.bundleID, paths: [metadata.appPath] + (existing?.companionPaths ?? []))
        let runningURLs = running.compactMap(\.bundleURL), isRunningNow = !running.isEmpty

        recentlyWrittenAt[ruleID] = ProcessInfo.processInfo.systemUptime
        beginWork()
        workQueue.async { [weak self] in
            let result = Self.performApply(
                loadImage: loadImage, metadata: metadata, existing: existing, ruleID: ruleID,
                newIconFileName: newIconFileName, roundCorners: roundCorners, storageDir: storageDir,
                runningURLs: runningURLs, isRunningNow: isRunningNow, refreshDock: refreshDock
            )
            if case .success = result { self?.scaleCheckedFiles.insert(newIconFileName) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.endWork()
                switch result {
                case .failure(.invalidImage):
                    self.lastNotice = Notice(kind: .error, message: strings.errorInvalidImage)
                case .failure(.applyFailed(let permissionDenied)):
                    if permissionDenied, let existing { self.statuses[existing.id] = .permissionDenied }
                    self.lastNotice = Notice(kind: .error, message: strings.errorApplyFailed)
                case .success(let (updatedRule, previewImage, needsRelaunch)):
                    self.recentlyWrittenAt[ruleID] = ProcessInfo.processInfo.systemUptime
                    if let oldIconFileName { self.previewCache.removeValue(forKey: oldIconFileName) }
                    self.previewCache[newIconFileName] = previewImage
                    if let idx = self.rules.firstIndex(where: { $0.id == ruleID }) { self.rules[idx] = updatedRule }
                    else { self.rules.insert(updatedRule, at: 0) }
                    self.statuses[ruleID] = .active
                    self.persistRules()
                    self.updateWatchers()
                    let fmt = needsRelaunch ? strings.noticeAppliedRelaunchFormat : strings.noticeAppliedFormat
                    self.lastNotice = Notice(kind: .info, message: String(format: fmt, metadata.appName),
                                             relaunchRuleID: needsRelaunch ? ruleID : nil)
                }
            }
        }
    }

    private enum ApplyError: Error { case invalidImage, applyFailed(permissionDenied: Bool) }

    private static func performApply(
        loadImage: () -> NSImage?, metadata: Support.BundleMetadata, existing: Support.IconRule?, ruleID: UUID,
        newIconFileName: String, roundCorners: Bool, storageDir: URL?, runningURLs: [URL],
        isRunningNow: Bool, refreshDock: Bool
    ) -> Result<(Support.IconRule, NSImage, Bool), ApplyError> {
        guard let image = loadImage(),
              let rep512 = Support.prepareIconBitmap(from: image, roundCorners: roundCorners),
              let pngData = rep512.representation(using: .png, properties: [:]) else {
            return .failure(.invalidImage)
        }
        guard let storageDir, PrivateFileStore.createDirectory(at: storageDir) else {
            return .failure(.applyFailed(permissionDenied: false))
        }
        let destination = storageDir.appendingPathComponent(newIconFileName, isDirectory: false)
        guard PrivateFileStore.write(pngData, to: destination) else {
            return .failure(.applyFailed(permissionDenied: false))
        }
        let multiRes = Support.multiResolutionIconImage(from: rep512)
        let targetURL = URL(fileURLWithPath: metadata.appPath, isDirectory: true)
        guard applyIcon(multiRes, to: targetURL) else {
            try? FileManager.default.removeItem(at: destination)
            return .failure(.applyFailed(permissionDenied: true))
        }
        let companions = Support.companionAppURLs(
            bundleID: metadata.bundleID, primaryPath: metadata.appPath,
            runningBundleURLs: runningURLs, recordedCompanionPaths: existing?.companionPaths ?? []
        )
        companions.forEach { _ = applyIcon(multiRes, to: $0) }
        if let old = existing?.iconFileName, old != newIconFileName {
            try? FileManager.default.removeItem(at: storageDir.appendingPathComponent(old))
        }
        if refreshDock { flushDockCacheAndRestart() }

        let preview: NSImage = multiRes.representations.first(where: { $0.pixelsWide == 128 }).map {
            let thumb = NSImage(size: NSSize(width: 128, height: 128))
            thumb.addRepresentation($0)
            return thumb
        } ?? Support.thumbnailImage(from: multiRes)

        let rule = Support.IconRule(
            id: ruleID, bundleID: metadata.bundleID, appName: metadata.appName, appPath: metadata.appPath,
            companionPaths: companions.map(\.path), iconFileName: newIconFileName, roundCorners: roundCorners,
            appliedBundleVersion: metadata.version, appliedIconInode: Support.iconFileInode(at: targetURL),
            reapplyCount: existing?.reapplyCount ?? 0
        )
        return .success((rule, preview, isRunningNow && (metadata.isMacCatalyst || !companions.isEmpty)))
    }

    func restoreOriginalIcon(for ruleID: UUID) {
        precondition(Thread.isMainThread)
        guard let rule = rules.first(where: { $0.id == ruleID }) else { return }
        let strings = self.strings, storageDir = Self.iconStorageDirectory, refreshDock = shouldRefreshDock
        let runningURLs = Self.runningApps(bundleID: rule.bundleID, paths: rule.allPaths).compactMap(\.bundleURL)

        recentlyWrittenAt[ruleID] = ProcessInfo.processInfo.systemUptime
        beginWork()
        workQueue.async { [weak self] in
            let resolvedURL: URL? = if case .found(let url, _) = Self.resolveApp(for: rule) { url } else { nil }
            let restored = resolvedURL.map { Self.applyIcon(nil, to: $0) } ?? true
            if restored {
                Support.companionAppURLs(
                    bundleID: rule.bundleID, primaryPath: resolvedURL?.path ?? rule.appPath,
                    runningBundleURLs: runningURLs, recordedCompanionPaths: rule.companionPaths
                ).forEach { _ = Self.applyIcon(nil, to: $0) }
                if let storageDir { try? FileManager.default.removeItem(at: storageDir.appendingPathComponent(rule.iconFileName)) }
                self?.scaleCheckedFiles.remove(rule.iconFileName)
                if refreshDock { Self.flushDockCacheAndRestart() }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.endWork()
                guard restored else {
                    self.statuses[ruleID] = .permissionDenied
                    self.lastNotice = Notice(kind: .error, message: strings.errorRestoreFailed)
                    return
                }
                self.recentlyWrittenAt.removeValue(forKey: ruleID)
                self.previewCache.removeValue(forKey: rule.iconFileName)
                self.rules.removeAll { $0.id == ruleID }
                self.statuses.removeValue(forKey: ruleID)
                self.persistRules()
                self.updateWatchers()
                self.lastNotice = Notice(kind: .info, message: String(format: strings.noticeRestoredFormat, rule.appName))
            }
        }
    }

    func relaunchApp(for ruleID: UUID) {
        precondition(Thread.isMainThread)
        guard let rule = rules.first(where: { $0.id == ruleID }) else { return }
        let running = Self.runningApps(bundleID: rule.bundleID, paths: rule.allPaths)
        running.forEach { $0.terminate() }

        DispatchQueue.global(qos: .utility).async {
            let launchURL: URL
            if case .found(let url, _) = Self.resolveApp(for: rule) { launchURL = url }
            else { launchURL = URL(fileURLWithPath: rule.appPath, isDirectory: true) }
            guard FileManager.default.fileExists(atPath: launchURL.path) else { return }

            let deadline = Date().addingTimeInterval(5.0)
            while Date() < deadline && running.contains(where: { !$0.isTerminated }) {
                Thread.sleep(forTimeInterval: 0.15)
            }
            Self.flushDockCacheAndRestart()
            Thread.sleep(forTimeInterval: 0.6)
            DispatchQueue.main.async {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: launchURL, configuration: config)
            }
        }
    }

    func verifyRule(id ruleID: UUID, force: Bool) {
        precondition(Thread.isMainThread)
        guard let rule = rules.first(where: { $0.id == ruleID }) else { return }
        verify([rule], force: force, notifyUser: force)
    }

    func verifyAllRules(force: Bool, notifyUser: Bool) {
        precondition(Thread.isMainThread)
        guard !rules.isEmpty else {
            if notifyUser { reportNotice(kind: .info, message: strings.noticeAllIntact) }
            return
        }
        verify(rules, force: force, notifyUser: notifyUser)
    }

    func refreshDock() {
        let strings = self.strings
        workQueue.async { [weak self] in
            Self.flushDockCacheAndRestart()
            DispatchQueue.main.async { self?.lastNotice = Notice(kind: .info, message: strings.noticeDockRefreshed) }
        }
    }

    // MARK: - Internal reconciliation

    private struct ReconcileOutcome: Sendable {
        let ruleID: UUID
        let expectedIconFileName: String
        let status: Support.RuleStatus
        var updatedRule: Support.IconRule? = nil
        var didReapply = false
        var didHealStoredImage = false
    }

    private func verify(_ targetRules: [Support.IconRule], force: Bool, notifyUser: Bool) {
        let storageDir = Self.iconStorageDirectory, refreshDock = shouldRefreshDock, strings = self.strings
        let runningByBundle = Dictionary(
            grouping: NSWorkspace.shared.runningApplications.compactMap { app -> (String, URL)? in
                app.bundleIdentifier.flatMap { bid in app.bundleURL.map { (bid, $0) } }
            }, by: \.0
        ).mapValues { $0.map(\.1) }

        if notifyUser { beginWork() }
        workQueue.async { [weak self] in
            guard let self else { return }
            let outcomes = targetRules.map { rule in
                self.reconcileRule(rule, storageDir: storageDir,
                                   runningBundleURLs: rule.bundleID.flatMap { runningByBundle[$0] } ?? [], force: force)
            }
            DispatchQueue.main.async {
                self.applyReconcileOutcomes(outcomes, shouldRefreshDock: refreshDock, notifyUser: notifyUser, strings: strings)
                if notifyUser { self.endWork() }
            }
        }
    }

    private func applyReconcileOutcomes(_ outcomes: [ReconcileOutcome], shouldRefreshDock: Bool,
                                        notifyUser: Bool, strings: IconChangerStrings) {
        var didMutate = false, reappliedCount = 0, permissionFailures = 0
        let now = ProcessInfo.processInfo.systemUptime
        for outcome in outcomes {
            // Skip stale outcomes for rules deleted or replaced while workQueue was running.
            guard let idx = rules.firstIndex(where: { $0.id == outcome.ruleID }),
                  rules[idx].iconFileName == outcome.expectedIconFileName else { continue }
            statuses[outcome.ruleID] = outcome.status
            if outcome.status == .permissionDenied { permissionFailures += 1 }
            if outcome.didReapply { recentlyWrittenAt[outcome.ruleID] = now; reappliedCount += 1 }
            if let updated = outcome.updatedRule {
                if outcome.didHealStoredImage { previewCache.removeValue(forKey: updated.iconFileName) }
                rules[idx] = updated; didMutate = true
            }
        }
        if didMutate {
            persistRules()
            if shouldWatch { refreshFSEventStream() }
        }
        if reappliedCount > 0 && shouldRefreshDock && now - lastAutoDockRefreshAt > 5 {
            lastAutoDockRefreshAt = now
            workQueue.async { Self.flushDockCacheAndRestart() }
        }
        if notifyUser {
            if reappliedCount > 0 {
                lastNotice = Notice(kind: .info, message: String(format: strings.noticeReappliedFormat, reappliedCount))
            } else if permissionFailures > 0 {
                lastNotice = Notice(kind: .error, message: strings.errorApplyFailed)
            } else {
                lastNotice = Notice(kind: .info, message: strings.noticeAllIntact)
            }
        }
    }

    private static func inspectStatus(of rule: Support.IconRule, storageDir: URL?) -> Support.RuleStatus {
        guard let storageDir, FileManager.default.fileExists(atPath: storageDir.appendingPathComponent(rule.iconFileName).path)
        else { return .iconFileMissing }
        switch resolveApp(for: rule) {
        case .unavailable(let status): return status
        case .found(let appURL, let metadata):
            return Support.hasIntactCustomIcon(
                at: appURL, expectedInode: rule.appliedIconInode,
                expectedVersion: rule.appliedBundleVersion, currentVersion: metadata.version
            ) ? .active : .needsReapply
        }
    }

    /// Runs on `workQueue`. Checks cheap on-disk state first and only decodes PNGs / builds
    /// multi-resolution bitmaps when an icon actually needs writing or one-time scale healing.
    private func reconcileRule(_ rule: Support.IconRule, storageDir: URL?,
                               runningBundleURLs: [URL], force: Bool) -> ReconcileOutcome {
        func outcome(_ status: Support.RuleStatus, updated: Support.IconRule? = nil,
                     reapplied: Bool = false, healed: Bool = false) -> ReconcileOutcome {
            ReconcileOutcome(ruleID: rule.id, expectedIconFileName: rule.iconFileName, status: status,
                             updatedRule: updated, didReapply: reapplied, didHealStoredImage: healed)
        }

        guard let storageDir else { return outcome(.iconFileMissing) }
        let iconURL = storageDir.appendingPathComponent(rule.iconFileName, isDirectory: false)
        guard FileManager.default.fileExists(atPath: iconURL.path) else { return outcome(.iconFileMissing) }
        let appURL: URL, metadata: Support.BundleMetadata
        switch Self.resolveApp(for: rule) {
        case .found(let url, let meta): appURL = url; metadata = meta
        case .unavailable(let status): return outcome(status)
        }

        let companions = Support.companionAppURLs(
            bundleID: metadata.bundleID, primaryPath: metadata.appPath,
            runningBundleURLs: runningBundleURLs, recordedCompanionPaths: rule.companionPaths
        )
        let primaryIntact = Support.hasIntactCustomIcon(
            at: appURL, expectedInode: rule.appliedIconInode,
            expectedVersion: rule.appliedBundleVersion, currentVersion: metadata.version
        )
        let staleCompanions = companions.filter { !Support.hasIntactCustomIcon(at: $0, expectedInode: nil, expectedVersion: nil) }

        var didHeal = false, healedRep: NSBitmapImageRep?, loadedData: Data?
        if scaleCheckedFiles.insert(rule.iconFileName).inserted {
            guard let data = try? Data(contentsOf: iconURL), let image = NSImage(data: data) else {
                scaleCheckedFiles.remove(rule.iconFileName)
                return outcome(.iconFileMissing)
            }
            if Support.needsScaleHealing(image: image),
               let rep = Support.prepareIconBitmap(from: image, roundCorners: rule.roundCorners),
               let png = rep.representation(using: .png, properties: [:]),
               PrivateFileStore.write(png, to: iconURL) {
                healedRep = rep; didHeal = true
            } else {
                loadedData = data
            }
        }

        let needsPrimary = !primaryIntact || force || didHeal
        let companionsToWrite = (force || didHeal) ? companions : staleCompanions
        if !needsPrimary && companionsToWrite.isEmpty {
            let companionPaths = companions.map(\.path)
            guard rule.appPath != metadata.appPath || rule.appName != metadata.appName || rule.companionPaths != companionPaths
            else { return outcome(.active) }
            var updated = rule
            updated.appPath = metadata.appPath; updated.appName = metadata.appName; updated.companionPaths = companionPaths
            return outcome(.active, updated: updated)
        }

        let multiRes: NSImage? = if let healedRep {
            Support.multiResolutionIconImage(from: healedRep)
        } else {
            (loadedData ?? (try? Data(contentsOf: iconURL))).flatMap(Support.multiResolutionIconImage(from:))
        }
        guard let multiRes else { return outcome(.iconFileMissing, healed: didHeal) }

        var anyApplied = false
        if needsPrimary {
            guard Self.applyIcon(multiRes, to: appURL) else { return outcome(.permissionDenied, healed: didHeal) }
            anyApplied = true
        }
        for companionURL in companionsToWrite where Self.applyIcon(multiRes, to: companionURL) { anyApplied = true }

        var updated = rule
        updated.appPath = metadata.appPath
        updated.appName = metadata.appName
        updated.companionPaths = companions.map(\.path)
        updated.appliedBundleVersion = metadata.version
        updated.appliedIconInode = Support.iconFileInode(at: appURL)
        if !primaryIntact && !didHeal { updated.reapplyCount += 1 }
        return outcome(.active, updated: updated, reapplied: anyApplied, healed: didHeal)
    }

    private static func runningApps(bundleID: String?, paths: [String]) -> [NSRunningApplication] {
        let normalized = Set(paths.map(Support.normalizedPath))
        return NSWorkspace.shared.runningApplications.filter { app in
            (bundleID?.isEmpty == false && app.bundleIdentifier == bundleID)
                || app.bundleURL.map { normalized.contains($0.standardizedFileURL.path) } == true
        }
    }

    private enum ResolvedApp { case found(URL, Support.BundleMetadata), unavailable(Support.RuleStatus) }

    private static func resolveApp(for rule: Support.IconRule) -> ResolvedApp {
        let direct = URL(fileURLWithPath: rule.appPath, isDirectory: true)
        switch Support.validateAppBundle(at: direct) {
        case .success(let meta): return .found(direct, meta)
        case .failure(.systemProtected): return .unavailable(.systemProtected)
        case .failure(.notAnApp): break
        }
        if let bundleID = rule.bundleID,
           let located = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           !Support.isInTrash(located.path) {
            switch Support.validateAppBundle(at: located) {
            case .success(let meta): return .found(located, meta)
            case .failure(.systemProtected): return .unavailable(.systemProtected)
            case .failure(.notAnApp): break
            }
        }
        return .unavailable(.appMissing)
    }

    static func applyIcon(_ image: NSImage?, to appURL: URL) -> Bool {
        if image != nil { _ = NSWorkspace.shared.setIcon(nil, forFile: appURL.path, options: []) }
        guard NSWorkspace.shared.setIcon(image, forFile: appURL.path, options: []) else { return false }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: appURL.path)
        NSWorkspace.shared.noteFileSystemChanged(appURL.path)
        if FileManager.default.isExecutableFile(atPath: lsregisterPath) { _ = Shell.run(lsregisterPath, ["-f", appURL.path]) }
        return true
    }

    static func flushDockCacheAndRestart() {
        if let cacheURL = Support.dockIconCacheURL(), FileManager.default.fileExists(atPath: cacheURL.path) {
            try? FileManager.default.removeItem(at: cacheURL)
        }
        _ = Shell.run("/usr/bin/killall", ["Dock"])
    }

    private func persistRules() {
        UserDefaults.standard.set(Support.encodeRules(rules), forKey: DefaultsKey.iconChangerRules)
    }
}
