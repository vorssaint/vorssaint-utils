// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreGraphics
import CoreServices

/// Reads window privacy from Chromium-family browsers off the main thread and
/// fills `BrowserPrivacyCache` before the switcher or Dock Preview needs it.
/// When consent is missing, denied, or a query fails, the cache records the
/// browser's windows as unknown, so enumeration hides their titles and
/// thumbnails instead of falling back to showing them.
final class BrowserPrivacyService: ObservableObject {
    enum PermissionAction: Equatable {
        case consent
        case denied
    }

    static let shared = BrowserPrivacyService()
    static let verdictsDidChangeNotification = Notification.Name("BrowserPrivacyService.verdictsDidChange")
    static let modeDidChangeNotification = Notification.Name("BrowserPrivacyService.modeDidChange")

    @Published private(set) var permissionAction: PermissionAction?

    private enum Access: Equatable {
        case granted, consent, denied, unavailable
    }

    private let queue = DispatchQueue(label: "com.vorssaint.browser-privacy", qos: .utility)
    private let lock = NSLock()
    private var active = false
    private var refreshTokens: [pid_t: UUID] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var defaultsObserver: NSObjectProtocol?
    private var shownVisibility: PrivateBrowserWindowVisibility = .showNormally
    private var permissionIssues: [String: Access] = [:]

    private init() {
        BrowserPrivacyCache.shared.onUnknownWindow = { [weak self] pid, bundleIdentifier in
            self?.scheduleRefresh(pid: pid, bundleIdentifier: bundleIdentifier)
        }
        defaultsObserver = DefaultsChangeObserver.observe { [weak self] in
            self?.syncWithPreferences()
        }
    }

    /// Stops all background work when neither window feature is engaged or the
    /// setting is back to showing windows normally.
    func syncWithPreferences() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            return
        }
        let defaults = UserDefaults.standard
        let visibility = PrivateBrowserWindowVisibility.mode(
            storedValue: defaults.string(forKey: DefaultsKey.privateBrowserWindowVisibility))
        let switcherEngaged = AppFeature.switcher.isAvailable
            && defaults.bool(forKey: DefaultsKey.switcherEnabled)
        let dockPreviewEngaged = AppFeature.dockPreview.isAvailable
            && defaults.bool(forKey: DefaultsKey.dockPreviewEnabled)
        let shouldRun = visibility != .showNormally && (switcherEngaged || dockPreviewEngaged)
        let previousVisibility = shownVisibility
        if !shouldRun {
            shownVisibility = .showNormally
            if active { stop() }
            BrowserPrivacyCache.shared.reset()
            if previousVisibility != .showNormally {
                NotificationCenter.default.post(name: Self.modeDidChangeNotification, object: nil)
            }
            return
        }
        shownVisibility = visibility
        BrowserPrivacyCache.shared.setVisibility(visibility)
        let visibilityChanged = previousVisibility != visibility
        let wasActive = active
        if !wasActive {
            start()
        } else if visibilityChanged {
            clearPreviewCache()
            NotificationCenter.default.post(name: Self.modeDidChangeNotification, object: nil)
        }
        if visibilityChanged, previousVisibility == .showNormally {
            clearPreviewCache()
            NotificationCenter.default.post(name: Self.modeDidChangeNotification, object: nil)
        }
        if !wasActive || visibilityChanged {
            refreshRunningBrowsers()
        }
    }

    /// Called when the user changes the setting. Consent is requested only
    /// from this explicit action, never from background window activity.
    func visibilityDidChange() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.visibilityDidChange() }
            return
        }
        syncWithPreferences()
        if active, shownVisibility != .showNormally {
            requestAccess()
        }
    }

    func resolvePermissionAction() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.resolvePermissionAction() }
            return
        }
        switch permissionAction {
        case .denied:
            Permissions.shared.openAutomationSettings()
        case .consent:
            requestAccess()
        case nil:
            break
        }
    }

    func requestAccess() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in self?.requestAccess() }
            return
        }
        guard isActive else { return }
        let targets = Self.runningBrowsers()
        guard !targets.isEmpty else { return }
        queue.async { [weak self] in
            guard let self, self.isActive else { return }
            var refresh: [(pid_t, String)] = []
            for (browser, app) in targets {
                let pid = app.processIdentifier
                guard let current = NSRunningApplication(processIdentifier: pid), !current.isTerminated,
                      current.bundleIdentifier == browser.bundleIdentifier else { continue }
                if Self.automationAccess(toPID: pid) == .consent {
                    _ = AppleScriptRunner.consentToAutomate(bundleID: browser.bundleIdentifier)
                }
                refresh.append((pid, browser.bundleIdentifier))
            }
            for (pid, bundleIdentifier) in refresh {
                self.scheduleRefresh(pid: pid, bundleIdentifier: bundleIdentifier, delay: 0)
            }
        }
    }

    private var isActive: Bool {
        lock.withLock { active }
    }

    private func start() {
        lock.withLock {
            active = true
            refreshTokens.removeAll()
        }
        permissionIssues.removeAll()
        permissionAction = nil
        installWorkspaceObservers()
    }

    private func stop() {
        lock.withLock {
            active = false
            refreshTokens.removeAll()
        }
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers = []
        permissionIssues.removeAll()
        permissionAction = nil
    }

    private func installWorkspaceObservers() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let refreshOn: (Notification) -> Void = { [weak self] note in
            guard let self, self.isActive,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleIdentifier = app.bundleIdentifier,
                  BrowserPrivacySupport.browser(forBundleIdentifier: bundleIdentifier) != nil else { return }
            self.scheduleRefresh(pid: app.processIdentifier, bundleIdentifier: bundleIdentifier, delay: 0)
        }
        let terminate: (Notification) -> Void = { [weak self] note in
            guard let self, self.isActive,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  let bundleIdentifier = app.bundleIdentifier,
                  BrowserPrivacySupport.browser(forBundleIdentifier: bundleIdentifier) != nil else { return }
            let pid = app.processIdentifier
            _ = self.lock.withLock { self.refreshTokens.removeValue(forKey: pid) }
            BrowserPrivacyCache.shared.removeBrowser(pid: pid)
            self.reportAccess(.unavailable, bundleIdentifier: bundleIdentifier)
        }
        workspaceObservers = [
            center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) {
                refreshOn($0)
            },
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                refreshOn($0)
            },
            center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
                terminate($0)
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.refreshRunningBrowsers()
            },
        ]
    }

    private func refreshRunningBrowsers() {
        for (browser, app) in Self.runningBrowsers() {
            scheduleRefresh(pid: app.processIdentifier, bundleIdentifier: browser.bundleIdentifier)
        }
    }

    private static func runningBrowsers() -> [(BrowserPrivateWindowBrowser, NSRunningApplication)] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated,
                  let browser = BrowserPrivacySupport.browser(forBundleIdentifier: app.bundleIdentifier) else {
                return nil
            }
            return (browser, app)
        }
    }

    private func scheduleRefresh(pid: pid_t,
                                 bundleIdentifier: String,
                                 delay: TimeInterval = 0.05) {
        guard pid > 0, BrowserPrivacySupport.browser(forBundleIdentifier: bundleIdentifier) != nil else { return }
        let token = UUID()
        let scheduled = lock.withLock { () -> Bool in
            guard active else { return false }
            refreshTokens[pid] = token
            return true
        }
        guard scheduled else { return }
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let current = self.lock.withLock { self.active && self.refreshTokens[pid] == token }
            guard current else { return }
            self.performRefresh(pid: pid, bundleIdentifier: bundleIdentifier, token: token)
        }
    }

    private func performRefresh(pid: pid_t, bundleIdentifier: String, token: UUID) {
        guard let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
              app.bundleIdentifier == bundleIdentifier else { return }
        let candidates = Self.candidateWindows(for: pid)
        let access = Self.automationAccess(toPID: pid)
        guard access == .granted else {
            reportAccess(access, bundleIdentifier: bundleIdentifier)
            recordUnknown(candidates: candidates, pid: pid, bundleIdentifier: bundleIdentifier, token: token)
            return
        }
        let result = AppleScriptRunner.runDetailed(
            BrowserPrivacySupport.queryScript(bundleIdentifier: bundleIdentifier))
        guard isCurrent(pid: pid, token: token) else { return }
        guard result.ok else {
            if result.errorNumber == -1743 || result.errorNumber == -1744 {
                reportAccess(.denied, bundleIdentifier: bundleIdentifier)
            }
            recordUnknown(candidates: candidates, pid: pid, bundleIdentifier: bundleIdentifier, token: token)
            return
        }
        guard let reported = BrowserPrivacySupport.parseReportedWindows(result.output) else {
            recordUnknown(candidates: candidates, pid: pid, bundleIdentifier: bundleIdentifier, token: token)
            return
        }
        let mapped = BrowserPrivacySupport.map(reported: reported, to: candidates)
        var kinds: [CGWindowID: BrowserPrivateWindowKind] = [:]
        for candidate in candidates {
            kinds[candidate.windowID] = mapped[candidate.windowID] ?? .unknown
        }
        guard isCurrent(pid: pid, token: token) else { return }
        let changed = BrowserPrivacyCache.shared.replaceWindows(for: pid,
                                                                bundleIdentifier: bundleIdentifier,
                                                                kinds: kinds)
        let restricted = Set(kinds.compactMap { $0.value == .normal ? nil : $0.key })
        forgetPreviewCache(restricted)
        reportAccess(.granted, bundleIdentifier: bundleIdentifier)
        if changed { postVerdictsChanged() }
    }

    private func recordUnknown(candidates: [BrowserPrivacySupport.WindowCandidate],
                               pid: pid_t,
                               bundleIdentifier: String,
                               token: UUID) {
        guard isCurrent(pid: pid, token: token) else { return }
        let kinds = Dictionary(uniqueKeysWithValues: candidates.map { ($0.windowID, BrowserPrivateWindowKind.unknown) })
        let changed = BrowserPrivacyCache.shared.replaceWindows(for: pid,
                                                                bundleIdentifier: bundleIdentifier,
                                                                kinds: kinds)
        forgetPreviewCache(Set(candidates.map(\.windowID)))
        if changed { postVerdictsChanged() }
    }

    private func isCurrent(pid: pid_t, token: UUID) -> Bool {
        lock.withLock { active && refreshTokens[pid] == token }
    }

    private func reportAccess(_ access: Access, bundleIdentifier: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.active else { return }
            switch access {
            case .granted:
                self.permissionIssues.removeValue(forKey: bundleIdentifier)
            case .consent:
                self.permissionIssues[bundleIdentifier] = .consent
            case .denied:
                self.permissionIssues[bundleIdentifier] = .denied
            case .unavailable:
                self.permissionIssues.removeValue(forKey: bundleIdentifier)
            }
            let values = Set(self.permissionIssues.values)
            self.permissionAction = values.contains(.denied) ? .denied
                : values.contains(.consent) ? .consent : nil
        }
    }

    private func postVerdictsChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.verdictsDidChangeNotification, object: nil)
        }
    }

    private func clearPreviewCache() {
        if Thread.isMainThread {
            WindowPreviewProvider.shared.forgetAll()
        } else {
            DispatchQueue.main.async {
                WindowPreviewProvider.shared.forgetAll()
            }
        }
    }

    private func forgetPreviewCache(_ windowIDs: Set<CGWindowID>) {
        guard !windowIDs.isEmpty else { return }
        DispatchQueue.main.async {
            WindowPreviewProvider.shared.forget(windowIDs: windowIDs)
        }
    }

    private static func automationAccess(toPID pid: pid_t) -> Access {
        guard pid > 0 else { return .unavailable }
        let address = NSAppleEventDescriptor(processIdentifier: pid)
        switch AEDeterminePermissionToAutomateTarget(address.aeDesc, typeWildCard, typeWildCard, false) {
        case noErr: return .granted
        case OSStatus(errAEEventWouldRequireUserConsent): return .consent
        case OSStatus(errAEEventNotPermitted): return .denied
        default: return .unavailable
        }
    }

    private static func candidateWindows(for pid: pid_t) -> [BrowserPrivacySupport.WindowCandidate] {
        let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return info.compactMap { row in
            guard (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let bounds = row[kCGWindowBounds as String] as? [String: Any] else { return nil }
            let frame = CGRect(
                x: (bounds["X"] as? NSNumber)?.doubleValue ?? 0,
                y: (bounds["Y"] as? NSNumber)?.doubleValue ?? 0,
                width: (bounds["Width"] as? NSNumber)?.doubleValue ?? 0,
                height: (bounds["Height"] as? NSNumber)?.doubleValue ?? 0)
            guard frame.width >= BrowserPrivacySupport.minimumWindowSize.width,
                  frame.height >= BrowserPrivacySupport.minimumWindowSize.height else { return nil }
            return BrowserPrivacySupport.WindowCandidate(windowID: CGWindowID(id), frame: frame)
        }
    }
}
