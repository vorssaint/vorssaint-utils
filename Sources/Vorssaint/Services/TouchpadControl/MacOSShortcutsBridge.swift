// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Discovers and executes shortcuts from the user's macOS Shortcuts app on
/// demand via `/usr/bin/shortcuts`. Never polls or runs background timers.
final class MacOSShortcutsBridge: ObservableObject {
    static let shared = MacOSShortcutsBridge()

    @Published private(set) var shortcuts: [MacOSShortcutInfo] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var hasLoadedOnce = false
    @Published private(set) var lastError: String?

    private let listQueue = DispatchQueue(label: "com.vorssaint.touchpad.shortcuts.list", qos: .userInitiated)
    private let runQueue = DispatchQueue(label: "com.vorssaint.touchpad.shortcuts.run",
                                         qos: .userInitiated,
                                         attributes: .concurrent)
    private var lastLoadedAt: TimeInterval = 0
    private var cacheGeneration: UInt64 = 0
    private let runStateLock = NSLock()
    private var inFlightRunKeys = Set<String>()
    private var activeRunCount = 0
    private static let maxConcurrentRuns = 3

    private init() {}

    /// Fetches the user's macOS Shortcuts asynchronously if stale (>10s) or forced.
    func refresh(force: Bool = false) {
        let performRefresh = { [self] in
            let now = ProcessInfo.processInfo.systemUptime
            if !force, hasLoadedOnce, now - lastLoadedAt < 10 {
                return
            }
            guard !isRefreshing else { return }
            isRefreshing = true
            lastError = nil
            let expectedGeneration = cacheGeneration

            listQueue.async { [weak self] in
                let result = Shell.run("/usr/bin/shortcuts", ["list", "--show-identifiers"], timeout: 6)
                let parsed: [MacOSShortcutInfo]
                let errorMessage: String?
                if result.status == 0 {
                    parsed = MacOSShortcutInfo.parseListOutput(result.output)
                    errorMessage = nil
                } else {
                    let fallback = Shell.run("/usr/bin/shortcuts", ["list"], timeout: 6)
                    if fallback.status == 0 {
                        parsed = MacOSShortcutInfo.parseListOutput(fallback.output)
                        errorMessage = nil
                    } else {
                        parsed = []
                        let trimmed = fallback.output.trimmingCharacters(in: .whitespacesAndNewlines)
                        errorMessage = trimmed.isEmpty ? "shortcuts exited \(fallback.status)" : trimmed
                    }
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.cacheGeneration == expectedGeneration else { return }
                    if errorMessage == nil {
                        self.shortcuts = parsed
                        self.hasLoadedOnce = true
                        self.lastLoadedAt = ProcessInfo.processInfo.systemUptime
                    }
                    self.lastError = errorMessage
                    self.isRefreshing = false
                }
            }
        }
        if Thread.isMainThread {
            performRefresh()
        } else {
            DispatchQueue.main.async(execute: performRefresh)
        }
    }

    /// Runs a persisted macOS Shortcut payload asynchronously without blocking
    /// the pointer or UI threads. Bounds concurrent runs, prevents duplicate
    /// in-flight runs for the same shortcut, validates non-flag arguments, and
    /// falls back from UUID to display name only when the ID is missing on this Mac.
    func run(storageValue: String, completion: @escaping (_ info: MacOSShortcutInfo?, _ ok: Bool) -> Void) {
        guard let target = MacOSShortcutInfo.decode(storageValue: storageValue) else {
            DispatchQueue.main.async { completion(nil, false) }
            return
        }
        let dedupKey = target.storageValue
        let accepted = runStateLock.withLock { () -> Bool in
            guard activeRunCount < Self.maxConcurrentRuns,
                  !inFlightRunKeys.contains(dedupKey) else { return false }
            activeRunCount += 1
            inFlightRunKeys.insert(dedupKey)
            return true
        }
        guard accepted else {
            DispatchQueue.main.async { completion(target, false) }
            return
        }
        let knownShortcuts: [MacOSShortcutInfo] = Thread.isMainThread ? shortcuts : []
        runQueue.async { [weak self] in
            defer {
                if let strongSelf = self {
                    strongSelf.runStateLock.withLock {
                        strongSelf.activeRunCount = max(0, strongSelf.activeRunCount - 1)
                        strongSelf.inFlightRunKeys.remove(dedupKey)
                    }
                }
            }
            var ok = false
            var missingByID = false
            if !target.id.isEmpty, MacOSShortcutInfo.isSafeArgument(target.id) {
                let res = Shell.run("/usr/bin/shortcuts", ["run", target.id], timeout: 30)
                ok = res.status == 0
                if !ok {
                    let lower = res.output.lowercased()
                    let idUnknownLocally = !knownShortcuts.isEmpty
                        && !knownShortcuts.contains(where: { $0.id.caseInsensitiveCompare(target.id) == .orderedSame })
                    missingByID = idUnknownLocally
                        || lower.contains("couldn’t find")
                        || lower.contains("couldn't find")
                        || lower.contains("not found")
                }
            } else {
                missingByID = true
            }
            if !ok, missingByID, !target.name.isEmpty, target.name != target.id,
               MacOSShortcutInfo.isSafeArgument(target.name) {
                ok = Shell.run("/usr/bin/shortcuts", ["run", target.name], timeout: 30).status == 0
            }
            DispatchQueue.main.async {
                completion(target, ok)
            }
        }
    }

    func openShortcutsApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Drops cached macOS Shortcuts and invalidates any in-flight refresh when
    /// Touchpad Control is uninstalled so removed features hold zero runtime data.
    func clearCache() {
        let apply = { [self] in
            cacheGeneration &+= 1
            shortcuts = []
            hasLoadedOnce = false
            lastLoadedAt = 0
            lastError = nil
            isRefreshing = false
        }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }
}
