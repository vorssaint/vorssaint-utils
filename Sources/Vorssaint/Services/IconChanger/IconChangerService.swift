// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreServices
import Foundation

/// Applies custom icons to macOS `.app` bundles via `NSWorkspace.setIcon` (which
/// writes `Icon\r` + `kHasCustomIcon` without invalidating code signatures), stores
/// private copies of each custom icon, and automatically reapplies them whenever an
/// app update replaces the bundle.
final class IconChangerService: ObservableObject {
    static let shared = IconChangerService()

    struct Notice: Equatable {
        enum Kind { case info, warning, error }
        let id = UUID()
        let kind: Kind
        let message: String
    }

    @Published private(set) var rules: [IconChangerSupport.IconRule] = []
    @Published private(set) var statuses: [UUID: IconChangerSupport.RuleStatus] = [:]
    @Published private(set) var isWorking = false
    @Published private(set) var lastNotice: Notice?

    private let workQueue = DispatchQueue(label: "com.vorssaint.utils.icon-changer", qos: .utility)
    private var fsStream: FSEventStreamRef?
    private var watchedPaths: [String] = []
    private var launchObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?
    private var periodicTimer: Timer?
    private var pendingChecks: [UUID: [DispatchWorkItem]] = [:]
    private var pendingBulkCheck: DispatchWorkItem?
    private var lastAutoDockRefreshAt: TimeInterval = 0
    private var previewCache: [String: NSImage] = [:]

    private init() {
        rules = IconChangerSupport.decodeRules(UserDefaults.standard.string(forKey: DefaultsKey.iconChangerRules))
    }

    // MARK: - Storage

    static var iconStorageDirectory: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("IconChanger", isDirectory: true)
    }

    func storedIconURL(for rule: IconChangerSupport.IconRule) -> URL? {
        Self.iconStorageDirectory?.appendingPathComponent(rule.iconFileName, isDirectory: false)
    }

    func cachedPreviewImage(for rule: IconChangerSupport.IconRule) -> NSImage? {
        if let cached = previewCache[rule.iconFileName] {
            return cached
        }
        guard let url = storedIconURL(for: rule),
              let image = NSImage(contentsOf: url)
        else { return nil }
        previewCache[rule.iconFileName] = image
        return image
    }

    // MARK: - Lifecycle & watchers

    func syncWithPreferences() {
        precondition(Thread.isMainThread)
        let shouldWatch = AppFeature.iconChanger.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerAutoReapply)
            && rules.contains(where: \.enabled)
        if shouldWatch {
            startWatching()
            // Catch updates that happened while Vorssaint was not running.
            verifyAllRules(force: false, notifyUser: false)
        } else {
            stopWatching()
        }
    }

    private func startWatching() {
        refreshFSEventStream()

        if launchObserver == nil {
            launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                self?.handleAppLifecycleNotification(notification)
            }
        }
        if terminateObserver == nil {
            terminateObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                self?.handleAppLifecycleNotification(notification)
            }
        }
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleBulkVerification(delay: 3.0)
            }
        }
        if periodicTimer == nil {
            // Lightweight safety net in case FSEvents dropped events or a volume remounted.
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
        if let launchObserver { NSWorkspace.shared.notificationCenter.removeObserver(launchObserver) }
        if let terminateObserver { NSWorkspace.shared.notificationCenter.removeObserver(terminateObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        launchObserver = nil
        terminateObserver = nil
        wakeObserver = nil
        periodicTimer?.invalidate()
        periodicTimer = nil
        cancelAllPendingChecks()
    }

    private func refreshFSEventStream() {
        let desired = IconChangerSupport.watchedParentDirectories(for: rules)
        if desired == watchedPaths, fsStream != nil { return }
        stopFSEventStream()
        guard !desired.isEmpty else { return }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagNoDefer
        )
        let callback: FSEventStreamCallback = { stream, _, count, paths, eventFlags, _ in
            let service = IconChangerService.shared
            guard stream == service.fsStream,
                  let cfPaths = unsafeBitCast(paths, to: NSArray.self) as? [String],
                  cfPaths.count == count else { return }
            let dropped = FSEventStreamEventFlags(
                kFSEventStreamEventFlagMustScanSubDirs
                    | kFSEventStreamEventFlagUserDropped
                    | kFSEventStreamEventFlagKernelDropped
                    | kFSEventStreamEventFlagEventIdsWrapped
            )
            var matchedIDs = Set<UUID>()
            var needsBulk = false
            for index in 0..<count {
                if eventFlags[index] & dropped != 0 {
                    needsBulk = true
                    break
                }
                for rule in IconChangerSupport.matchingRules(forEventPath: cfPaths[index], rules: service.rules) {
                    matchedIDs.insert(rule.id)
                }
            }
            if needsBulk {
                service.scheduleBulkVerification(delay: 2.5)
            } else {
                for id in matchedIDs {
                    service.scheduleVerification(for: id)
                }
            }
        }

        guard let created = FSEventStreamCreate(
            nil,
            callback,
            nil,
            desired as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            1.0,
            flags
        ) else { return }

        FSEventStreamSetDispatchQueue(created, .main)
        guard FSEventStreamStart(created) else {
            FSEventStreamInvalidate(created)
            FSEventStreamRelease(created)
            return
        }
        fsStream = created
        watchedPaths = desired
    }

    private func stopFSEventStream() {
        guard let stream = fsStream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        fsStream = nil
        watchedPaths = []
    }

    private func handleAppLifecycleNotification(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        let bundleID = app.bundleIdentifier
        let bundlePath = app.bundleURL?.standardizedFileURL.path
        for rule in rules where rule.enabled {
            let matchesBundle = bundleID != nil && rule.bundleID == bundleID
            let matchesPath = bundlePath != nil && IconChangerSupport.normalizedPath(rule.appPath) == bundlePath
            if matchesBundle || matchesPath {
                scheduleVerification(for: rule.id)
            }
        }
    }

    /// Coalesces bursts of filesystem writes during an app update (Sparkle, Squirrel,
    /// Homebrew, App Store) by checking after 2 seconds and again at 6 seconds.
    private func scheduleVerification(for ruleID: UUID) {
        if let existing = pendingChecks[ruleID] {
            existing.forEach { $0.cancel() }
        }
        let first = DispatchWorkItem { [weak self] in
            self?.verifyRule(id: ruleID, force: false)
        }
        let followUp = DispatchWorkItem { [weak self] in
            self?.verifyRule(id: ruleID, force: false)
            self?.pendingChecks.removeValue(forKey: ruleID)
        }
        pendingChecks[ruleID] = [first, followUp]
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: first)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: followUp)
    }

    private func scheduleBulkVerification(delay: TimeInterval) {
        pendingBulkCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.pendingBulkCheck = nil
            self?.verifyAllRules(force: false, notifyUser: false)
        }
        pendingBulkCheck = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelAllPendingChecks() {
        for items in pendingChecks.values {
            items.forEach { $0.cancel() }
        }
        pendingChecks.removeAll()
        pendingBulkCheck?.cancel()
        pendingBulkCheck = nil
    }

    // MARK: - User Actions

    func clearNotice() {
        lastNotice = nil
    }

    func reportNotice(kind: Notice.Kind, message: String) {
        lastNotice = Notice(kind: kind, message: message)
    }

    func refreshStatuses() {
        let currentRules = rules
        let storageDir = Self.iconStorageDirectory
        workQueue.async { [weak self] in
            var next: [UUID: IconChangerSupport.RuleStatus] = [:]
            for rule in currentRules {
                next[rule.id] = Self.inspectStatus(of: rule, storageDir: storageDir)
            }
            DispatchQueue.main.async { [weak self] in
                self?.statuses = next
            }
        }
    }

    func applyCustomIcon(imageURL: URL, toAppAt appURL: URL, roundCorners: Bool) {
        let strings = FeatureStrings.iconChanger(L10n.shared.language)
        guard let image = IconChangerSupport.loadSourceImage(from: imageURL) else {
            lastNotice = Notice(kind: .error, message: strings.errorInvalidImage)
            return
        }
        applyCustomIcon(nsImage: image, toAppAt: appURL, roundCorners: roundCorners)
    }

    func applyCustomIcon(nsImage: NSImage, toAppAt appURL: URL, roundCorners: Bool) {
        precondition(Thread.isMainThread)
        let strings = FeatureStrings.iconChanger(L10n.shared.language)
        let validation = IconChangerSupport.validateAppBundle(at: appURL)
        let metadata: IconChangerSupport.BundleMetadata
        switch validation {
        case .success(let value):
            metadata = value
        case .failure(.systemProtected):
            lastNotice = Notice(kind: .warning, message: strings.errorSystemApp)
            return
        case .failure(.notAnApp):
            lastNotice = Notice(kind: .error, message: strings.errorNotAnApp)
            return
        }

        guard let pngData = IconChangerSupport.prepareIconPNGData(from: nsImage, roundCorners: roundCorners) else {
            lastNotice = Notice(kind: .error, message: strings.errorInvalidImage)
            return
        }

        let existingIndex = IconChangerSupport.findExistingRuleIndex(
            in: rules, bundleID: metadata.bundleID, appPath: metadata.appPath
        )
        let existingRule = existingIndex.map { rules[$0] }
        let ruleID = existingRule?.id ?? UUID()
        let newIconFileName = "\(ruleID.uuidString)-\(Int(Date().timeIntervalSince1970)).png"
        let oldIconFileName = existingRule?.iconFileName
        let storageDir = Self.iconStorageDirectory
        let shouldRefreshDock = UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerRefreshDock)

        isWorking = true
        workQueue.async { [weak self] in
            guard let storageDir,
                  PrivateFileStore.createDirectory(at: storageDir)
            else {
                DispatchQueue.main.async {
                    self?.isWorking = false
                    self?.lastNotice = Notice(kind: .error, message: strings.errorApplyFailed)
                }
                return
            }

            let destination = storageDir.appendingPathComponent(newIconFileName, isDirectory: false)
            guard PrivateFileStore.write(pngData, to: destination),
                  let storedImage = NSImage(data: pngData)
            else {
                DispatchQueue.main.async {
                    self?.isWorking = false
                    self?.lastNotice = Notice(kind: .error, message: strings.errorApplyFailed)
                }
                return
            }

            let targetURL = URL(fileURLWithPath: metadata.appPath, isDirectory: true)
            let applied = Self.writeCustomIcon(storedImage, to: targetURL)
            guard applied else {
                try? FileManager.default.removeItem(at: destination)
                DispatchQueue.main.async {
                    self?.isWorking = false
                    if let existingRule {
                        self?.statuses[existingRule.id] = .permissionDenied
                    }
                    self?.lastNotice = Notice(kind: .error, message: strings.errorApplyFailed)
                }
                return
            }

            if let oldIconFileName, oldIconFileName != newIconFileName {
                let oldURL = storageDir.appendingPathComponent(oldIconFileName, isDirectory: false)
                try? FileManager.default.removeItem(at: oldURL)
            }

            let inode = IconChangerSupport.iconFileInode(at: targetURL)
            let updatedRule = IconChangerSupport.IconRule(
                id: ruleID,
                bundleID: metadata.bundleID,
                appName: metadata.appName,
                appPath: metadata.appPath,
                iconFileName: newIconFileName,
                roundCorners: roundCorners,
                appliedBundleVersion: metadata.version,
                appliedIconInode: inode,
                appliedInfoModTime: metadata.infoModTime,
                lastAppliedAt: Date(),
                reapplyCount: existingRule?.reapplyCount ?? 0,
                enabled: true
            )

            if shouldRefreshDock {
                _ = Shell.run("/usr/bin/killall", ["Dock"])
            }

            DispatchQueue.main.async {
                guard let self else { return }
                if let oldIconFileName {
                    self.previewCache.removeValue(forKey: oldIconFileName)
                }
                self.previewCache[newIconFileName] = storedImage
                if let idx = self.rules.firstIndex(where: { $0.id == ruleID }) {
                    self.rules[idx] = updatedRule
                } else {
                    self.rules.insert(updatedRule, at: 0)
                }
                self.statuses[ruleID] = .active
                self.persistRules()
                self.syncWithPreferences()
                self.isWorking = false
                self.lastNotice = Notice(
                    kind: .info,
                    message: String(format: strings.noticeAppliedFormat, metadata.appName)
                )
            }
        }
    }

    func restoreOriginalIcon(for ruleID: UUID) {
        precondition(Thread.isMainThread)
        guard let rule = rules.first(where: { $0.id == ruleID }) else { return }
        let strings = FeatureStrings.iconChanger(L10n.shared.language)
        let storageDir = Self.iconStorageDirectory
        let shouldRefreshDock = UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerRefreshDock)

        isWorking = true
        workQueue.async { [weak self] in
            let resolvedURL = Self.resolveAppURL(for: rule)
            var restoredOnDisk = true
            if let resolvedURL {
                restoredOnDisk = Self.clearCustomIcon(at: resolvedURL)
            }

            guard restoredOnDisk else {
                DispatchQueue.main.async {
                    self?.isWorking = false
                    self?.statuses[ruleID] = .permissionDenied
                    self?.lastNotice = Notice(kind: .error, message: strings.errorRestoreFailed)
                }
                return
            }

            if let storageDir {
                let iconURL = storageDir.appendingPathComponent(rule.iconFileName, isDirectory: false)
                try? FileManager.default.removeItem(at: iconURL)
            }
            if shouldRefreshDock {
                _ = Shell.run("/usr/bin/killall", ["Dock"])
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.previewCache.removeValue(forKey: rule.iconFileName)
                self.rules.removeAll { $0.id == ruleID }
                self.statuses.removeValue(forKey: ruleID)
                self.persistRules()
                self.syncWithPreferences()
                self.isWorking = false
                self.lastNotice = Notice(
                    kind: .info,
                    message: String(format: strings.noticeRestoredFormat, rule.appName)
                )
            }
        }
    }

    func verifyRule(id ruleID: UUID, force: Bool) {
        precondition(Thread.isMainThread)
        guard let rule = rules.first(where: { $0.id == ruleID }) else { return }
        let storageDir = Self.iconStorageDirectory
        let shouldRefreshDock = UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerRefreshDock)
        let strings = FeatureStrings.iconChanger(L10n.shared.language)

        workQueue.async { [weak self] in
            let outcome = Self.reconcileRule(rule, storageDir: storageDir, force: force)
            DispatchQueue.main.async {
                guard let self else { return }
                self.applyReconcileOutcomes([outcome],
                                            shouldRefreshDock: shouldRefreshDock,
                                            notifyUser: force,
                                            strings: strings)
            }
        }
    }

    func verifyAllRules(force: Bool, notifyUser: Bool) {
        precondition(Thread.isMainThread)
        let currentRules = rules.filter(\.enabled)
        guard !currentRules.isEmpty else {
            if notifyUser {
                let strings = FeatureStrings.iconChanger(L10n.shared.language)
                lastNotice = Notice(kind: .info, message: strings.noticeAllIntact)
            }
            return
        }
        let storageDir = Self.iconStorageDirectory
        let shouldRefreshDock = UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerRefreshDock)
        let strings = FeatureStrings.iconChanger(L10n.shared.language)
        if notifyUser { isWorking = true }

        workQueue.async { [weak self] in
            let outcomes = currentRules.map { Self.reconcileRule($0, storageDir: storageDir, force: force) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.applyReconcileOutcomes(outcomes,
                                            shouldRefreshDock: shouldRefreshDock,
                                            notifyUser: notifyUser,
                                            strings: strings)
                if notifyUser { self.isWorking = false }
            }
        }
    }

    func refreshDock() {
        let strings = FeatureStrings.iconChanger(L10n.shared.language)
        workQueue.async { [weak self] in
            _ = Shell.run("/usr/bin/killall", ["Dock"])
            DispatchQueue.main.async {
                self?.lastNotice = Notice(kind: .info, message: strings.noticeDockRefreshed)
            }
        }
    }

    // MARK: - Internal reconciliation

    private struct ReconcileOutcome: Sendable {
        let ruleID: UUID
        let status: IconChangerSupport.RuleStatus
        let updatedRule: IconChangerSupport.IconRule?
        let didReapply: Bool
    }

    private func applyReconcileOutcomes(_ outcomes: [ReconcileOutcome],
                                        shouldRefreshDock: Bool,
                                        notifyUser: Bool,
                                        strings: IconChangerStrings) {
        var didMutateRules = false
        var reappliedCount = 0
        var permissionFailures = 0

        for outcome in outcomes {
            statuses[outcome.ruleID] = outcome.status
            if outcome.status == .permissionDenied {
                permissionFailures += 1
            }
            if let updated = outcome.updatedRule,
               let idx = rules.firstIndex(where: { $0.id == outcome.ruleID }) {
                rules[idx] = updated
                didMutateRules = true
            }
            if outcome.didReapply {
                reappliedCount += 1
            }
        }

        if didMutateRules {
            persistRules()
            if AppFeature.iconChanger.isAvailable
                && UserDefaults.standard.bool(forKey: DefaultsKey.iconChangerAutoReapply) {
                refreshFSEventStream()
            }
        }

        if reappliedCount > 0 && shouldRefreshDock {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastAutoDockRefreshAt > 5 {
                lastAutoDockRefreshAt = now
                workQueue.async { _ = Shell.run("/usr/bin/killall", ["Dock"]) }
            }
        }

        if notifyUser {
            if reappliedCount > 0 {
                lastNotice = Notice(
                    kind: .info,
                    message: String(format: strings.noticeReappliedFormat, reappliedCount)
                )
            } else if permissionFailures > 0 {
                lastNotice = Notice(kind: .error, message: strings.errorApplyFailed)
            } else {
                lastNotice = Notice(kind: .info, message: strings.noticeAllIntact)
            }
        }
    }

    private static func inspectStatus(of rule: IconChangerSupport.IconRule,
                                      storageDir: URL?) -> IconChangerSupport.RuleStatus {
        guard let storageDir,
              FileManager.default.fileExists(atPath: storageDir.appendingPathComponent(rule.iconFileName).path)
        else { return .iconFileMissing }

        guard let appURL = resolveAppURL(for: rule) else { return .appMissing }
        if IconChangerSupport.isSystemProtectedPath(appURL.path) { return .systemProtected }
        let intact = IconChangerSupport.hasIntactCustomIcon(
            at: appURL,
            expectedInode: rule.appliedIconInode,
            expectedVersion: rule.appliedBundleVersion
        )
        return intact ? .active : .needsReapply
    }

    private static func reconcileRule(_ rule: IconChangerSupport.IconRule,
                                      storageDir: URL?,
                                      force: Bool) -> ReconcileOutcome {
        guard let storageDir else {
            return ReconcileOutcome(ruleID: rule.id, status: .iconFileMissing, updatedRule: nil, didReapply: false)
        }
        let iconURL = storageDir.appendingPathComponent(rule.iconFileName, isDirectory: false)
        guard FileManager.default.fileExists(atPath: iconURL.path),
              let storedImage = NSImage(contentsOf: iconURL)
        else {
            return ReconcileOutcome(ruleID: rule.id, status: .iconFileMissing, updatedRule: nil, didReapply: false)
        }

        guard let appURL = resolveAppURL(for: rule) else {
            return ReconcileOutcome(ruleID: rule.id, status: .appMissing, updatedRule: nil, didReapply: false)
        }
        guard case .success(let metadata) = IconChangerSupport.validateAppBundle(at: appURL) else {
            let status: IconChangerSupport.RuleStatus = IconChangerSupport.isSystemProtectedPath(appURL.path)
                ? .systemProtected : .appMissing
            return ReconcileOutcome(ruleID: rule.id, status: status, updatedRule: nil, didReapply: false)
        }

        let intact = IconChangerSupport.hasIntactCustomIcon(
            at: appURL,
            expectedInode: rule.appliedIconInode,
            expectedVersion: rule.appliedBundleVersion
        )

        if intact && !force {
            var updated = rule
            if updated.appPath != metadata.appPath || updated.appName != metadata.appName {
                updated.appPath = metadata.appPath
                updated.appName = metadata.appName
                return ReconcileOutcome(ruleID: rule.id, status: .active, updatedRule: updated, didReapply: false)
            }
            return ReconcileOutcome(ruleID: rule.id, status: .active, updatedRule: nil, didReapply: false)
        }

        let iconWasLost = !intact
        guard writeCustomIcon(storedImage, to: appURL) else {
            return ReconcileOutcome(ruleID: rule.id, status: .permissionDenied, updatedRule: nil, didReapply: false)
        }

        var updated = rule
        updated.appPath = metadata.appPath
        updated.appName = metadata.appName
        updated.appliedBundleVersion = metadata.version
        updated.appliedIconInode = IconChangerSupport.iconFileInode(at: appURL)
        updated.appliedInfoModTime = metadata.infoModTime
        updated.lastAppliedAt = Date()
        if iconWasLost {
            updated.reapplyCount += 1
        }
        return ReconcileOutcome(ruleID: rule.id, status: .active, updatedRule: updated, didReapply: true)
    }

    private static func resolveAppURL(for rule: IconChangerSupport.IconRule) -> URL? {
        let direct = URL(fileURLWithPath: rule.appPath, isDirectory: true)
        if case .success = IconChangerSupport.validateAppBundle(at: direct) {
            return direct
        }
        if let bundleID = rule.bundleID,
           let located = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           !IconChangerSupport.isInTrash(located.path),
           case .success = IconChangerSupport.validateAppBundle(at: located) {
            return located
        }
        return nil
    }

    static func writeCustomIcon(_ image: NSImage, to appURL: URL) -> Bool {
        let ok = NSWorkspace.shared.setIcon(image, forFile: appURL.path, options: [])
        guard ok else { return false }
        touchBundleAndNotify(at: appURL)
        return true
    }

    static func clearCustomIcon(at appURL: URL) -> Bool {
        let ok = NSWorkspace.shared.setIcon(nil, forFile: appURL.path, options: [])
        guard ok else { return false }
        touchBundleAndNotify(at: appURL)
        return true
    }

    private static func touchBundleAndNotify(at appURL: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: appURL.path)
        NSWorkspace.shared.noteFileSystemChanged(appURL.path)
    }

    private func persistRules() {
        UserDefaults.standard.set(IconChangerSupport.encodeRules(rules), forKey: DefaultsKey.iconChangerRules)
    }
}
