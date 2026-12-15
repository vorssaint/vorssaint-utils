// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreServices
import Foundation

/// Applies custom icons to `.app` bundles via `NSWorkspace.setIcon` (preserving code
/// signatures), syncs companion bundles, flushes Dock/LS caches, and reapplies after updates.
final class IconChangerService: ObservableObject {
    typealias Support = IconChangerSupport
    static let shared = IconChangerService()

    struct Notice: Equatable {
        enum Kind { case info, warning, error }
        let id = UUID()
        let kind: Kind
        let message: String
        var relaunchRuleID: UUID? = nil
        var opensAppManagementSettings = false
        var offersDockRefresh = false
    }

    @Published private(set) var rules: [Support.IconRule] = []
    @Published private(set) var statuses: [UUID: Support.RuleStatus] = [:]
    @Published private(set) var isWorking = false
    @Published private(set) var lastNotice: Notice?
    @Published private(set) var hasAppManagementAccess = false
    @Published var permissionPromptMessage: String?

    private static let lsregisterPath =
        "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    private let workQueue = DispatchQueue(label: "com.vorssaint.utils.icon-changer", qos: .utility)
    private var activeWorkCount = 0 { didSet { isWorking = activeWorkCount > 0 } }
    private var fsStream: FSEventStreamRef?
    private var watchedPaths: [String] = []
    private var observers: [NSObjectProtocol] = []
    private var periodicTimer: Timer?
    private var pendingChecks: [UUID?: DispatchWorkItem] = [:]
    private var recentlyWrittenAt: [UUID: TimeInterval] = [:]
    private var lastAutoDockRefreshAt: TimeInterval = 0
    private var previewCache: [String: NSImage] = [:]
    private var scaleCheckedFiles: Set<String> = [] // workQueue-only

    private init() {
        rules = Support.decodeRules(UserDefaults.standard.string(forKey: DefaultsKey.iconChangerRules))
        hasAppManagementAccess = !rules.isEmpty
        if hasAppManagementAccess {
            Permissions.shared.recordAppManagementAccess(true)
        }
    }

    private var strings: IconChangerStrings { FeatureStrings.iconChanger(L10n.shared.language) }
    private var shouldRefreshDock: Bool { UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerRefreshDock) }
    private var shouldWatch: Bool {
        AppFeature.iconChanger.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerAutoReapply) && !rules.isEmpty
    }

    static var iconStorageDirectory: URL? { PrivateFileStore.containerURL?.appendingPathComponent("IconChanger", isDirectory: true) }

    func cachedPreviewImage(for rule: Support.IconRule) -> NSImage? {
        if let cached = previewCache[rule.iconFileName] { return cached }
        guard let url = Self.iconStorageDirectory?.appendingPathComponent(rule.iconFileName, isDirectory: false),
              let image = NSImage(contentsOf: url) else { return nil }
        let thumb = Support.thumbnailImage(from: image)
        previewCache[rule.iconFileName] = thumb
        return thumb
    }

    // MARK: - Lifecycle & watchers

    func syncWithPreferences() { updateWatchers(verifyIfActive: true) }

    private func updateWatchers(verifyIfActive: Bool = false) {
        precondition(Thread.isMainThread)
        guard shouldWatch else { stopWatching(); return }
        refreshFSEventStream()
        if observers.isEmpty {
            let nc = NSWorkspace.shared.notificationCenter
            observers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map {
                nc.addObserver(forName: $0, object: nil, queue: .main) { [weak self] in self?.handleAppLifecycle($0) }
            } + [nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleCheck(delay: 3.0)
            }]
        }
        if periodicTimer == nil {
            let timer = Timer(timeInterval: 900, repeats: true) { [weak self] _ in self?.verifyAllRules(force: false, notifyUser: false) }
            timer.tolerance = 180
            RunLoop.main.add(timer, forMode: .common)
            periodicTimer = timer
        }
        if verifyIfActive { verifyAllRules(force: false, notifyUser: false) }
    }

    private func stopWatching() {
        stopFSEventStream()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }; observers.removeAll()
        periodicTimer?.invalidate(); periodicTimer = nil
        pendingChecks.values.forEach { $0.cancel() }; pendingChecks.removeAll()
    }

    private func stopFSEventStream() {
        guard let stream = fsStream else { return }
        FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream)
        fsStream = nil; watchedPaths = []
    }

    private func refreshFSEventStream() {
        let desired = Support.watchedParentDirectories(for: rules)
        if desired == watchedPaths, fsStream != nil { return }
        stopFSEventStream()
        guard !desired.isEmpty else { return }

        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        let callback: FSEventStreamCallback = { stream, _, count, paths, eventFlags, _ in
            let s = IconChangerService.shared
            guard stream == s.fsStream, let cfPaths = unsafeBitCast(paths, to: NSArray.self) as? [String], cfPaths.count == count else { return }
            let dropped = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
                | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagEventIdsWrapped)
            let now = ProcessInfo.processInfo.systemUptime
            var matched = Set<UUID>()
            for i in 0..<count {
                if eventFlags[i] & dropped != 0 { s.scheduleCheck(delay: 2.5); return }
                for rule in Support.matchingRules(forEventPath: cfPaths[i], rules: s.rules) where now - (s.recentlyWrittenAt[rule.id] ?? -10) >= 4 {
                    matched.insert(rule.id)
                }
            }
            matched.forEach { s.scheduleCheck($0) }
        }
        guard let created = FSEventStreamCreate(nil, callback, nil, desired as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags) else { return }
        FSEventStreamSetDispatchQueue(created, .main)
        guard FSEventStreamStart(created) else { FSEventStreamInvalidate(created); FSEventStreamRelease(created); return }
        fsStream = created; watchedPaths = desired
    }

    private func handleAppLifecycle(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        let bid = app.bundleIdentifier, path = app.bundleURL?.standardizedFileURL.path, now = ProcessInfo.processInfo.systemUptime
        for rule in rules where now - (recentlyWrittenAt[rule.id] ?? -10) >= 4 {
            if (bid != nil && rule.bundleID == bid) || (path != nil && rule.allPaths.contains { Support.normalizedPath($0) == path }) {
                scheduleCheck(rule.id)
            }
        }
    }

    private func scheduleCheck(_ ruleID: UUID? = nil, delay: TimeInterval = 2.5) {
        pendingChecks[ruleID]?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.pendingChecks.removeValue(forKey: ruleID)
            if let ruleID { self?.verifyRule(id: ruleID, force: false) } else { self?.verifyAllRules(force: false, notifyUser: false) }
        }
        pendingChecks[ruleID] = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    // MARK: - User Actions

    func clearNotice() { lastNotice = nil }
    func reportNotice(kind: Notice.Kind, message: String) { lastNotice = Notice(kind: kind, message: message) }
    func refreshStatuses() { precondition(Thread.isMainThread); if !rules.isEmpty { verify(rules, mode: .inspect, notifyUser: false) } }

    func applyCustomIcon(imageURL: URL, toAppAt appURL: URL, roundCorners: Bool) {
        applyCustomIcon(loadImage: { Support.loadSourceImage(from: imageURL) }, toAppAt: appURL, roundCorners: roundCorners)
    }

    func applyCustomIcon(nsImage: NSImage, toAppAt appURL: URL, roundCorners: Bool) {
        applyCustomIcon(loadImage: { nsImage }, toAppAt: appURL, roundCorners: roundCorners)
    }

    private func applyCustomIcon(loadImage: @escaping () -> NSImage?, toAppAt appURL: URL, roundCorners: Bool) {
        precondition(Thread.isMainThread)
        let strings = self.strings, meta: Support.BundleMetadata
        switch Support.validateAppBundle(at: appURL) {
        case .success(let value): meta = value
        case .failure(.systemProtected): reportNotice(kind: .warning, message: strings.errorSystemApp); return
        case .failure(.notAnApp): reportNotice(kind: .error, message: strings.errorNotAnApp); return
        }

        let existing = Support.findExistingRuleIndex(in: rules, bundleID: meta.bundleID, appPath: meta.appPath).map { rules[$0] }
        let ruleID = existing?.id ?? UUID()
        let newFile = "\(ruleID.uuidString)-\(UUID().uuidString.prefix(8)).png"
        let storageDir = Self.iconStorageDirectory, refreshDock = shouldRefreshDock
        let running = Self.runningApps(bundleID: meta.bundleID, paths: [meta.appPath] + (existing?.companionPaths ?? []))
        let runningURLs = running.compactMap(\.bundleURL), isRunningNow = !running.isEmpty

        recentlyWrittenAt[ruleID] = ProcessInfo.processInfo.systemUptime
        activeWorkCount += 1
        workQueue.async { [weak self] in
            var permDenied = false
            func run(_ img: NSImage) -> (rule: Support.IconRule, preview: NSImage, relaunch: Bool)? {
                guard let rep512 = Support.prepareIconBitmap(from: img, roundCorners: roundCorners),
                      let png = rep512.representation(using: .png, properties: [:]) else { return nil }
                guard let dir = storageDir, PrivateFileStore.createDirectory(at: dir) else { return nil }
                let dest = dir.appendingPathComponent(newFile, isDirectory: false)
                guard PrivateFileStore.write(png, to: dest) else { return nil }
                let multiRes = Support.multiResolutionIconImage(from: rep512)
                let targetURL = URL(fileURLWithPath: meta.appPath, isDirectory: true)
                guard Self.applyIcon(multiRes, to: targetURL) else {
                    try? FileManager.default.removeItem(at: dest); permDenied = true; return nil
                }
                let companions = Support.companionAppURLs(bundleID: meta.bundleID, primaryPath: meta.appPath,
                                                          runningBundleURLs: runningURLs, recordedCompanionPaths: existing?.companionPaths ?? [])
                companions.forEach { _ = Self.applyIcon(multiRes, to: $0) }
                if let old = existing?.iconFileName, old != newFile { try? FileManager.default.removeItem(at: dir.appendingPathComponent(old)) }
                if refreshDock { Self.flushDockCacheAndRestart() }
                self?.scaleCheckedFiles.insert(newFile)
                let preview = multiRes.representations.compactMap { $0 as? NSBitmapImageRep }.first { $0.pixelsWide == 128 }
                    .map(Support.image(from:)) ?? Support.thumbnailImage(from: multiRes)
                let rule = Support.IconRule(
                    id: ruleID, bundleID: meta.bundleID, appName: meta.appName, appPath: meta.appPath,
                    companionPaths: companions.map(\.path), iconFileName: newFile, roundCorners: roundCorners,
                    appliedBundleVersion: meta.version, appliedIconInode: Support.iconFileInode(at: targetURL),
                    reapplyCount: existing?.reapplyCount ?? 0
                )
                return (rule, preview, isRunningNow && (meta.isMacCatalyst || !companions.isEmpty))
            }

            let img = loadImage()
            let outcome = img.flatMap(run)
            let errMsg = img == nil ? strings.errorInvalidImage : strings.errorApplyFailed

            DispatchQueue.main.async {
                guard let self else { return }
                self.activeWorkCount -= 1
                guard let outcome else {
                    if permDenied {
                        if let existing { self.statuses[existing.id] = .permissionDenied }
                        self.hasAppManagementAccess = false
                        Permissions.shared.recordAppManagementAccess(false)
                        self.permissionPromptMessage = errMsg
                    }
                    self.lastNotice = Notice(kind: .error, message: errMsg, opensAppManagementSettings: permDenied); return
                }
                self.hasAppManagementAccess = true
                Permissions.shared.recordAppManagementAccess(true)
                let kind: Notice.Kind = meta.hasDockTilePlugIn ? .warning : .info
                let fmt = meta.hasDockTilePlugIn ? strings.noticeAppliedDockPlugInFormat
                    : outcome.relaunch ? strings.noticeAppliedRelaunchFormat : strings.noticeAppliedFormat
                let relaunchID = (outcome.relaunch || (meta.hasDockTilePlugIn && isRunningNow)) ? ruleID : nil
                self.commitRule(ruleID: ruleID, updated: outcome.rule, oldIconFile: existing?.iconFileName, preview: outcome.preview,
                                notice: Notice(kind: kind, message: String(format: fmt, meta.appName),
                                               relaunchRuleID: relaunchID, offersDockRefresh: !refreshDock))
            }
        }
    }

    func restoreOriginalIcon(for ruleID: UUID) {
        precondition(Thread.isMainThread)
        guard let rule = rules.first(where: { $0.id == ruleID }) else { return }
        let strings = self.strings, storageDir = Self.iconStorageDirectory, refreshDock = shouldRefreshDock
        let runningURLs = Self.runningApps(bundleID: rule.bundleID, paths: rule.allPaths).compactMap(\.bundleURL)

        recentlyWrittenAt[ruleID] = ProcessInfo.processInfo.systemUptime
        activeWorkCount += 1
        workQueue.async { [weak self] in
            let primaryURL: URL? = if case .found(let url, _) = Self.resolveApp(for: rule) { url } else { nil }
            let restored = primaryURL.map { Self.applyIcon(nil, to: $0) } ?? true
            if restored {
                Support.companionAppURLs(bundleID: rule.bundleID, primaryPath: primaryURL?.path ?? rule.appPath,
                                         runningBundleURLs: runningURLs, recordedCompanionPaths: rule.companionPaths)
                    .forEach { _ = Self.applyIcon(nil, to: $0) }
                if let storageDir { try? FileManager.default.removeItem(at: storageDir.appendingPathComponent(rule.iconFileName)) }
                self?.scaleCheckedFiles.remove(rule.iconFileName)
                if refreshDock { Self.flushDockCacheAndRestart() }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.activeWorkCount -= 1
                guard restored else {
                    self.statuses[ruleID] = .permissionDenied
                    self.hasAppManagementAccess = false
                    Permissions.shared.recordAppManagementAccess(false)
                    self.permissionPromptMessage = strings.errorRestoreFailed
                    self.lastNotice = Notice(kind: .error, message: strings.errorRestoreFailed, opensAppManagementSettings: true); return
                }
                if primaryURL != nil {
                    self.hasAppManagementAccess = true
                    Permissions.shared.recordAppManagementAccess(true)
                }
                self.commitRule(ruleID: ruleID, updated: nil, oldIconFile: rule.iconFileName,
                                notice: Notice(kind: .info, message: String(format: strings.noticeRestoredFormat, rule.appName)))
            }
        }
    }

    private func commitRule(ruleID: UUID, updated: Support.IconRule?, oldIconFile: String?, preview: NSImage? = nil, notice: Notice) {
        if let oldIconFile { previewCache.removeValue(forKey: oldIconFile) }
        if let updated {
            recentlyWrittenAt[ruleID] = ProcessInfo.processInfo.systemUptime
            if let preview { previewCache[updated.iconFileName] = preview }
            if let idx = rules.firstIndex(where: { $0.id == ruleID }) { rules[idx] = updated } else { rules.insert(updated, at: 0) }
            statuses[ruleID] = .active
        } else {
            recentlyWrittenAt.removeValue(forKey: ruleID)
            rules.removeAll { $0.id == ruleID }; statuses.removeValue(forKey: ruleID)
        }
        UserDefaults.standard.set(Support.encodeRules(rules), forKey: DefaultsKey.iconChangerRules)
        updateWatchers()
        lastNotice = notice
    }

    func relaunchApp(for ruleID: UUID) {
        precondition(Thread.isMainThread)
        guard let rule = rules.first(where: { $0.id == ruleID }) else { return }
        let running = Self.runningApps(bundleID: rule.bundleID, paths: rule.allPaths)
        running.forEach { $0.terminate() }

        DispatchQueue.global(qos: .utility).async {
            let launchURL: URL = if case .found(let url, _) = Self.resolveApp(for: rule) { url }
            else { URL(fileURLWithPath: rule.appPath, isDirectory: true) }
            guard FileManager.default.fileExists(atPath: launchURL.path) else { return }
            let deadline = Date().addingTimeInterval(5.0)
            while Date() < deadline && running.contains(where: { !$0.isTerminated }) { Thread.sleep(forTimeInterval: 0.15) }
            Self.flushDockCacheAndRestart()
            Thread.sleep(forTimeInterval: 0.6)
            DispatchQueue.main.async {
                let cfg = NSWorkspace.OpenConfiguration(); cfg.activates = true
                NSWorkspace.shared.openApplication(at: launchURL, configuration: cfg)
            }
        }
    }

    func verifyRule(id ruleID: UUID, force: Bool) {
        precondition(Thread.isMainThread)
        if let rule = rules.first(where: { $0.id == ruleID }) { verify([rule], mode: force ? .force : .auto, notifyUser: force) }
    }

    func verifyAllRules(force: Bool, notifyUser: Bool) {
        precondition(Thread.isMainThread)
        guard !rules.isEmpty else { if notifyUser { reportNotice(kind: .info, message: strings.noticeAllIntact) }; return }
        verify(rules, mode: force ? .force : .auto, notifyUser: notifyUser)
    }

    func refreshDock() {
        let strings = self.strings
        workQueue.async { [weak self] in
            Self.flushDockCacheAndRestart()
            DispatchQueue.main.async { self?.lastNotice = Notice(kind: .info, message: strings.noticeDockRefreshed) }
        }
    }

    // MARK: - Reconciliation

    private enum VerifyMode { case inspect, auto, force }
    private enum ResolvedApp { case found(URL, Support.BundleMetadata), unavailable(Support.RuleStatus) }
    private struct ReconcileOutcome: Sendable {
        let ruleID: UUID
        let iconFileName: String
        let status: Support.RuleStatus
        var updatedRule: Support.IconRule? = nil
        var didReapply = false
        var didHeal = false
    }

    private func verify(_ targetRules: [Support.IconRule], mode: VerifyMode, notifyUser: Bool) {
        let storageDir = Self.iconStorageDirectory, refreshDock = shouldRefreshDock, strings = self.strings
        let runningByBundle: [String: [URL]] = mode == .inspect ? [:] : Dictionary(
            grouping: NSWorkspace.shared.runningApplications.compactMap { app in
                app.bundleIdentifier.flatMap { bid in app.bundleURL.map { (bid, $0) } }
            }, by: \.0
        ).mapValues { $0.map(\.1) }

        if notifyUser { activeWorkCount += 1 }
        workQueue.async { [weak self] in
            guard let self else { return }
            let outcomes = targetRules.map {
                self.reconcileRule($0, storageDir: storageDir, runningURLs: $0.bundleID.flatMap { runningByBundle[$0] } ?? [], mode: mode)
            }
            DispatchQueue.main.async {
                self.applyOutcomes(outcomes, refreshDock: refreshDock, notifyUser: notifyUser, strings: strings)
                if notifyUser { self.activeWorkCount -= 1 }
            }
        }
    }

    private func applyOutcomes(_ outcomes: [ReconcileOutcome], refreshDock: Bool, notifyUser: Bool, strings: IconChangerStrings) {
        var didMutate = false, reapplied = 0, permFailures = 0
        let now = ProcessInfo.processInfo.systemUptime
        for o in outcomes {
            guard let idx = rules.firstIndex(where: { $0.id == o.ruleID }), rules[idx].iconFileName == o.iconFileName else { continue }
            statuses[o.ruleID] = o.status
            if o.status == .permissionDenied { permFailures += 1 }
            if o.didReapply { recentlyWrittenAt[o.ruleID] = now; reapplied += 1 }
            if let updated = o.updatedRule {
                if o.didHeal { previewCache.removeValue(forKey: updated.iconFileName) }
                rules[idx] = updated; didMutate = true
            }
        }
        if didMutate {
            UserDefaults.standard.set(Support.encodeRules(rules), forKey: DefaultsKey.iconChangerRules)
            if shouldWatch { refreshFSEventStream() }
        }
        if reapplied > 0 && refreshDock && now - lastAutoDockRefreshAt > 5 {
            lastAutoDockRefreshAt = now; workQueue.async { Self.flushDockCacheAndRestart() }
        }
        if permFailures > 0 {
            hasAppManagementAccess = false
            Permissions.shared.recordAppManagementAccess(false)
        } else if reapplied > 0 {
            hasAppManagementAccess = true
            Permissions.shared.recordAppManagementAccess(true)
        }
        if notifyUser {
            if reapplied > 0 {
                lastNotice = Notice(kind: .info, message: String(format: strings.noticeReappliedFormat, reapplied), offersDockRefresh: !refreshDock)
            } else if permFailures > 0 {
                permissionPromptMessage = strings.errorApplyFailed
                lastNotice = Notice(kind: .error, message: strings.errorApplyFailed, opensAppManagementSettings: true)
            } else {
                lastNotice = Notice(kind: .info, message: strings.noticeAllIntact)
            }
        }
    }

    private func reconcileRule(_ rule: Support.IconRule, storageDir: URL?, runningURLs: [URL], mode: VerifyMode) -> ReconcileOutcome {
        func res(_ status: Support.RuleStatus, updated: Support.IconRule? = nil, reapplied: Bool = false, healed: Bool = false) -> ReconcileOutcome {
            ReconcileOutcome(ruleID: rule.id, iconFileName: rule.iconFileName, status: status, updatedRule: updated, didReapply: reapplied, didHeal: healed)
        }
        guard let storageDir else { return res(.iconFileMissing) }
        let iconURL = storageDir.appendingPathComponent(rule.iconFileName, isDirectory: false)
        guard FileManager.default.fileExists(atPath: iconURL.path) else { return res(.iconFileMissing) }
        let appURL: URL, meta: Support.BundleMetadata
        switch Self.resolveApp(for: rule) {
        case .found(let url, let m): appURL = url; meta = m
        case .unavailable(let status): return res(status)
        }

        let primaryIntact = Support.hasIntactCustomIcon(
            at: appURL, expectedInode: rule.appliedIconInode, expectedVersion: rule.appliedBundleVersion, currentVersion: meta.version
        )
        if mode == .inspect { return res(primaryIntact ? .active : .needsReapply) }

        let companions = Support.companionAppURLs(bundleID: meta.bundleID, primaryPath: meta.appPath,
                                                  runningBundleURLs: runningURLs, recordedCompanionPaths: rule.companionPaths)
        var didHeal = false, pngData: Data?
        if scaleCheckedFiles.insert(rule.iconFileName).inserted {
            guard let data = try? Data(contentsOf: iconURL), let img = NSImage(data: data) else {
                scaleCheckedFiles.remove(rule.iconFileName); return res(.iconFileMissing)
            }
            if Support.needsScaleHealing(image: img), let healed = Support.prepareIconPNGData(from: img, roundCorners: rule.roundCorners),
               PrivateFileStore.write(healed, to: iconURL) { pngData = healed; didHeal = true } else { pngData = data }
        }

        let force = mode == .force, needsPrimary = !primaryIntact || force || didHeal
        let targets = (force || didHeal) ? companions : companions.filter { !Support.hasIntactCustomIcon(at: $0, expectedInode: nil, expectedVersion: nil) }
        if !needsPrimary && targets.isEmpty {
            let compPaths = companions.map(\.path)
            guard rule.appPath != meta.appPath || rule.appName != meta.appName || rule.companionPaths != compPaths else { return res(.active) }
            var updated = rule; updated.appPath = meta.appPath; updated.appName = meta.appName; updated.companionPaths = compPaths
            return res(.active, updated: updated)
        }

        guard let data = pngData ?? (try? Data(contentsOf: iconURL)), let multiRes = Support.multiResolutionIconImage(from: data) else {
            return res(.iconFileMissing, healed: didHeal)
        }
        var anyApplied = false
        if needsPrimary {
            guard Self.applyIcon(multiRes, to: appURL) else { return res(.permissionDenied, healed: didHeal) }
            anyApplied = true
        }
        for url in targets where Self.applyIcon(multiRes, to: url) { anyApplied = true }

        var updated = rule
        updated.appPath = meta.appPath; updated.appName = meta.appName; updated.companionPaths = companions.map(\.path)
        updated.appliedBundleVersion = meta.version; updated.appliedIconInode = Support.iconFileInode(at: appURL)
        if !primaryIntact && !didHeal { updated.reapplyCount += 1 }
        return res(.active, updated: updated, reapplied: anyApplied, healed: didHeal)
    }

    private static func runningApps(bundleID: String?, paths: [String]) -> [NSRunningApplication] {
        let norm = Set(paths.map(Support.normalizedPath))
        return NSWorkspace.shared.runningApplications.filter {
            (bundleID?.isEmpty == false && $0.bundleIdentifier == bundleID) || $0.bundleURL.map { norm.contains($0.standardizedFileURL.path) } == true
        }
    }

    private static func resolveApp(for rule: Support.IconRule) -> ResolvedApp {
        var candidates = [URL(fileURLWithPath: rule.appPath, isDirectory: true)]
        if let bid = rule.bundleID, let located = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid), !Support.isInTrash(located.path) {
            candidates.append(located)
        }
        for url in candidates {
            switch Support.validateAppBundle(at: url) {
            case .success(let meta): return .found(url, meta)
            case .failure(.systemProtected): return .unavailable(.systemProtected)
            case .failure(.notAnApp): continue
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

    /// Flushes IconServices + Dock icon caches and restarts Dock so custom icons appear immediately.
    static func flushDockCacheAndRestart() {
        let fm = FileManager.default
        _ = Shell.run("/usr/bin/killall", ["iconservicesagent"])
        if let cacheURL = Support.dockIconCacheURL(), fm.fileExists(atPath: cacheURL.path) {
            try? fm.removeItem(at: cacheURL)
        }
        if let isDir = Support.iconServicesCacheDirectoryURL(),
           let items = try? fm.contentsOfDirectory(at: isDir, includingPropertiesForKeys: nil) {
            items.forEach { try? fm.removeItem(at: $0) }
        }
        _ = Shell.run("/usr/bin/killall", ["Dock"])
    }
}
