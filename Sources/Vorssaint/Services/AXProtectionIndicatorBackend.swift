// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Darwin
import notify

/// The shipping suppression backend for the macOS 27.3 "System & App Protection
/// Override" indicator.
///
/// macOS owns the indicator in three places:
///
/// 1. The Live Activity, one flag per client. `/usr/lib/libAccessibility.dylib`
///    exposes `_AXAPIUsageSetLiveActivityHiddenForClient` and
///    `_AXAPIUsageLiveActivityHiddenForClient`. The flag is stored in
///    `com.apple.universalaccess` under `APIUsageLiveActivityHiddenClients`.
///    macOS can refuse the in-process write (no access, ad-hoc signing) while
///    still reporting success to the caller, and the getter can return the
///    unsaved cache; verification reads from disk via a subprocess, and
///    `defaults write` is tried before declaring failure.
/// 2. The fallback menu-bar status item, drawn from AXVisualSupportAgent's
///    `NSStatusItem VisibleCC Item-0` preference in both host scopes.
/// 3. Control Center's `trackedApplications` allowlist, which decides whether
///    AXVisualSupportAgent may appear in the menu bar at all. On some macOS
///    versions the status-item preference alone is ineffective.
///
/// The backend captures all three surfaces before the first write and puts
/// them back exactly on restore, deleting keys that did not exist originally.
/// No permission is changed; nothing is written outside those three locations.
struct AXProtectionIndicatorBackend: ProtectionIndicatorBackend {
    typealias GetHiddenFn = @convention(c) (CFString) -> Bool
    typealias SetHiddenFn = @convention(c) (CFString, Bool) -> Bool

    /// The private C entry points, injectable so tests run against a domain of
    /// their own without touching the real accessibility state.
    struct Symbols {
        var getHidden: GetHiddenFn?
        var setHidden: SetHiddenFn?

        static let live: Symbols = {
            let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_LAZY)
            func symbol<T>(_ name: String, as type: T.Type) -> T? {
                guard let handle, let raw = dlsym(handle, name) else { return nil }
                return unsafeBitCast(raw, to: T.self)
            }
            return Symbols(
                getHidden: symbol("_AXAPIUsageLiveActivityHiddenForClient", as: GetHiddenFn.self),
                setHidden: symbol("_AXAPIUsageSetLiveActivityHiddenForClient", as: SetHiddenFn.self))
        }()
    }

    let clientID: String
    let symbols: Symbols
    /// The domain and key holding the fallback icon's visibility.
    let statusItemDomain: String
    let statusItemKey: String
    /// Control Center's group-container preferences domain (the plist path
    /// without the `.plist` suffix), holding `trackedApplications`.
    let controlCenterDomainPath: String
    /// The domain holding the Live Activity hidden-clients list. Injectable so
    /// tests exercise the same code against a domain of their own.
    let universalAccessDomain: String
    /// Runs `/usr/bin/defaults` with the given arguments and returns stdout
    /// data on success.  Injected by tests; defaults to the real subprocess.
    let defaultsRunner: ([String]) -> Data?

    /// Posted by `_AXAPIUsageSetLiveActivityHiddenForClient` after it saves;
    /// AXVisualSupportAgent re-reads the hidden-clients list on it.
    private static let laChangedNotification =
        "com.apple.accessibility.api-usage.live-activity-hidden-clients.changed"
    /// AXVisualSupportAgent's bundle id: the Control Center allowlist entry
    /// that decides whether the fallback icon is allowed in the menu bar.
    private static let axVSABundleID = "com.apple.accessibility.AXVisualSupportAgent"

    init(clientID: String,
         symbols: Symbols = .live,
         statusItemDomain: String = "com.apple.accessibility.AXVisualSupportAgent",
         statusItemKey: String = "NSStatusItem VisibleCC Item-0",
         controlCenterDomainPath: String? = nil,
         universalAccessDomain: String = "com.apple.universalaccess",
         defaultsRunner: @escaping ([String]) -> Data? = AXProtectionIndicatorBackend.liveDefaultsRunner) {
        self.clientID = clientID
        self.symbols = symbols
        self.statusItemDomain = statusItemDomain
        self.statusItemKey = statusItemKey
        self.controlCenterDomainPath = controlCenterDomainPath
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(
                    "Library/Group Containers/group.com.apple.controlcenter"
                    + "/Library/Preferences/group.com.apple.controlcenter").path
        self.universalAccessDomain = universalAccessDomain
        self.defaultsRunner = defaultsRunner
    }

    /// The shipping `defaults` subprocess: a fresh process reads what cfprefsd
    /// actually saved, bypassing this process's CFPreferences cache.
    static let liveDefaultsRunner: ([String]) -> Data? = { arguments in
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = arguments
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return proc.terminationStatus == 0 ? data : nil
    }

    var isAvailable: Bool {
        symbols.getHidden != nil && symbols.setHidden != nil
    }

    func currentState() -> ProtectionIndicatorOrigin {
        let controlCenter = controlCenterSnapshot()
        return ProtectionIndicatorOrigin(
            liveActivityHidden: symbols.getHidden?(clientID as CFString) ?? false,
            fallbackIconPreference: readVisibility(host: kCFPreferencesCurrentHost),
            fallbackIconPreferenceAnyHost: readVisibility(host: kCFPreferencesAnyHost),
            fallbackIconAnyHostCaptured: true,
            controlCenterAllowlistCaptured: controlCenter.captured,
            controlCenterAllowlistAllowed: controlCenter.allowed)
    }

    // MARK: - apply / restore

    func apply(bundleID: String) -> Bool {
        guard let setHidden = symbols.setHidden else { return false }
        let origin = currentState()
        let ccAllowedBefore = origin.controlCenterAllowlistAllowed

        // 1. Live Activity.  The setter can claim success when cfprefsd refused
        //    the write, so read the persisted list from a fresh process and
        //    fall back to `defaults write` when it did not stick.
        _ = setHidden(bundleID as CFString, true)
        let liveOK = verifyLiveActivitySaved(clientID: bundleID, hidden: true)
        if !liveOK {
            _ = setHidden(bundleID as CFString, origin.liveActivityHidden)
        }

        // 2. Fallback icon status-item preference, both host scopes.
        let currentOK = writeVisibilityWithDefaultsFallback(false, host: kCFPreferencesCurrentHost)
        let anyOK = writeVisibilityWithDefaultsFallback(false, host: kCFPreferencesAnyHost)

        // 3. Control Center allowlist entry for AXVisualSupportAgent.
        let ccOK = writeControlCenterAllowed(for: Self.axVSABundleID, allowed: false)

        guard liveOK && currentOK && anyOK && ccOK else {
            // Partial failure — put back exactly what was captured.
            _ = setHidden(bundleID as CFString, origin.liveActivityHidden)
            _ = verifyLiveActivitySaved(clientID: bundleID, hidden: origin.liveActivityHidden)
            _ = writeVisibility(origin.fallbackIconPreference, host: kCFPreferencesCurrentHost)
            if origin.fallbackIconAnyHostCaptured {
                _ = writeVisibility(origin.fallbackIconPreferenceAnyHost, host: kCFPreferencesAnyHost)
            }
            if origin.controlCenterAllowlistCaptured {
                _ = restoreControlCenter(for: Self.axVSABundleID, wasAllowed: ccAllowedBefore)
            }
            return false
        }
        return true
    }

    func restore(to origin: ProtectionIndicatorOrigin, bundleID: String) -> Bool {
        var ok = true
        if let setHidden = symbols.setHidden {
            _ = setHidden(bundleID as CFString, origin.liveActivityHidden)
        }
        // Restore is verified the same way apply is: the in-process setter can
        // lie, so confirm the persisted list flipped back, using `defaults
        // write` when it did not.
        if symbols.setHidden != nil {
            if !verifyLiveActivitySaved(clientID: bundleID, hidden: origin.liveActivityHidden) {
                ok = false
            }
        }
        if !writeVisibility(origin.fallbackIconPreference, host: kCFPreferencesCurrentHost) { ok = false }
        if origin.fallbackIconAnyHostCaptured,
           !writeVisibility(origin.fallbackIconPreferenceAnyHost, host: kCFPreferencesAnyHost) {
            ok = false
        }
        // Only restore the Control Center entry when the marker captured it:
        // an older marker predates this field and must leave that list alone.
        if origin.controlCenterAllowlistCaptured {
            if !restoreControlCenter(for: Self.axVSABundleID, wasAllowed: origin.controlCenterAllowlistAllowed) {
                ok = false
            }
        }
        return ok
    }

    // MARK: - Live Activity verified write

    /// After the private setter runs, verify from disk that `clientID` really
    /// landed in `APIUsageLiveActivityHiddenClients`.  If the write was refused
    /// — the setter still returns success — rewrite the list with
    /// `/usr/bin/defaults write`, which bypasses the in-process CFPreferences
    /// cache, then post the notification the setter would have posted.
    /// Returns true only when the persisted list confirms the change.
    private func verifyLiveActivitySaved(clientID: String, hidden: Bool) -> Bool {
        guard let persisted = persistedHiddenClients() else { return false }
        if persisted.contains(clientID) == hidden { return true }

        var updated = persisted
        if hidden {
            updated.append(clientID)
        } else {
            updated.removeAll { $0 == clientID }
        }
        var args = ["write", universalAccessDomain,
                    "APIUsageLiveActivityHiddenClients", "-array"]
        args.append(contentsOf: updated)
        guard defaultsRunner(args) != nil else { return false }
        notify_post(Self.laChangedNotification)
        return persistedHiddenClients()?.contains(clientID) == hidden
    }

    /// Reads `APIUsageLiveActivityHiddenClients` from `com.apple.universalaccess`
    /// through `/usr/bin/defaults export` — a fresh process, so it sees what
    /// cfprefsd actually saved rather than this process's cache.  A missing key
    /// is an empty list; nil means the read itself failed.
    private func persistedHiddenClients() -> [String]? {
        guard let data = defaultsRunner(["export", universalAccessDomain, "-"]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any]
        else { return nil }
        guard let raw = plist["APIUsageLiveActivityHiddenClients"] else { return [] }
        return raw as? [String]
    }

    // MARK: - Fallback icon preference

    /// The visibility key in one host scope. `nil` means the key does not exist,
    /// which is the normal state on a Mac that has never shown the fallback icon.
    func readVisibility(host: CFString) -> Bool? {
        let domain = statusItemDomain as CFString
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host)
        let raw = CFPreferencesCopyValue(statusItemKey as CFString, domain,
                                         kCFPreferencesCurrentUser, host)
        return raw as? Bool
    }

    /// Write the visibility key; if CFPreferences was refused (false return),
    /// fall back to `/usr/bin/defaults delete` which runs with the access grant.
    @discardableResult
    private func writeVisibilityWithDefaultsFallback(_ value: Bool?, host: CFString) -> Bool {
        if writeVisibility(value, host: host) { return true }
        guard value == false || value == nil else { return false }
        var args = ["delete", statusItemDomain, statusItemKey]
        if host == kCFPreferencesCurrentHost { args.insert("-currentHost", at: 1) }
        return defaultsRunner(args) != nil
    }

    /// Write the visibility key, or delete it when `value` is nil so a key that
    /// never existed is not left behind as `false`.
    @discardableResult
    func writeVisibility(_ value: Bool?, host: CFString) -> Bool {
        let domain = statusItemDomain as CFString
        CFPreferencesSetValue(statusItemKey as CFString, value as CFPropertyList?,
                              domain, kCFPreferencesCurrentUser, host)
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host)
    }

    // MARK: - Control Center trackedApplications allowlist

    /// A read of the Control Center allowlist: whether it was readable and the
    /// captured keep-state for AXVisualSupportAgent.
    private struct ControlCenterSnapshot {
        var captured: Bool
        var allowed: Bool?
    }

    /// Reads the allowlist for `trackedApplications` from Control Center's
    /// group-container domain, plus the captured keep-state for AXVisualSupportAgent.
    private func controlCenterSnapshot() -> ControlCenterSnapshot {
        guard let data = controlCenterTrackedData() else {
            return ControlCenterSnapshot(captured: false, allowed: nil)
        }
        guard let entries = Self.entries(from: data) else {
            return ControlCenterSnapshot(captured: false, allowed: nil)
        }
        return ControlCenterSnapshot(captured: true,
                                     allowed: Self.trackedAllowed(for: Self.axVSABundleID, in: entries))
    }

    /// The raw `trackedApplications` value from Control Center's group-container
    /// domain.  nil when the domain cannot be read.
    private func controlCenterTrackedData() -> Data? {
        let domain = controlCenterDomainPath as CFString
        _ = CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue("trackedApplications" as CFString, domain,
                                      kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data
    }

    private static func entries(from data: Data) -> [Any]? {
        try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any]
    }

    /// Writes a new `trackedApplications` value to Control Center's group-container
    /// domain, letting cfprefsd own the write (so readers are notified) rather
    /// than replacing the plist directly.
    private func writeControlCenterTrackedData(_ data: Data) -> Bool {
        let domain = controlCenterDomainPath as CFString
        CFPreferencesSetValue("trackedApplications" as CFString, data as CFData, domain,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            && (controlCenterTrackedData() == data)
    }

    private static func trackedAllowed(for bundleID: String, in entries: [Any]) -> Bool? {
        for index in stride(from: 0, to: entries.count - 1, by: 2) {
            guard let key = entries[index] as? [String: Any],
                  (key["bundle"] as? [String: Any])?["_0"] as? String == bundleID,
                  let value = entries[index + 1] as? [String: Any],
                  let allowed = value["isAllowed"] as? Bool
            else { continue }
            return allowed
        }
        return nil
    }

    /// Updates or adds AXVisualSupportAgent's allowlist entry to `allowed`.
    /// Returns true only when the change is readable back from the domain.
    private func writeControlCenterAllowed(for bundleID: String, allowed: Bool) -> Bool {
        guard let data = controlCenterTrackedData(),
              let entries = Self.entries(from: data),
              let updated = Self.trackedSetting(allowed, for: bundleID, in: entries),
              let out = try? PropertyListSerialization.data(fromPropertyList: updated,
                                                             format: .binary, options: 0)
        else { return false }
        return writeControlCenterTrackedData(out)
            && (controlCenterSnapshot().allowed == allowed)
    }

    /// Restores the allowlist entry to `wasAllowed`: the captured value when
    /// the entry existed, or removal when it was absent (nil).
    private func restoreControlCenter(for bundleID: String, wasAllowed: Bool?) -> Bool {
        guard let data = controlCenterTrackedData(),
              let entries = Self.entries(from: data),
              let updated = Self.trackedSetting(wasAllowed, for: bundleID, in: entries),
              let out = try? PropertyListSerialization.data(fromPropertyList: updated,
                                                             format: .binary, options: 0)
        else { return false }
        return writeControlCenterTrackedData(out)
    }

    /// Sets (or removes, when `allowed` is nil) the allowlist entry for a
    /// bundle id. Adding a missing entry mirrors Control Center's own record
    /// shape: the bundle key followed by a value with `isAllowed`, `location`
    /// and `menuItemLocations`. Returns nil on malformed input.
    private static func trackedSetting(_ allowed: Bool?,
                                       for bundleID: String,
                                       in entries: [Any]) -> [Any]? {
        var result = entries
        let indices = stride(from: 0, to: result.count - 1, by: 2).filter { index in
            guard let key = result[index] as? [String: Any] else { return false }
            return (key["bundle"] as? [String: Any])?["_0"] as? String == bundleID
        }
        if indices.isEmpty {
            guard allowed == false else { return result }
            let key = ["bundle": ["_0": bundleID]]
            let value: [String: Any] = ["isAllowed": false,
                                        "location": key,
                                        "menuItemLocations": [key]]
            result.insert(contentsOf: [key, value], at: 0)
            return result
        }
        if allowed == nil {
            for index in indices.reversed() { result.removeSubrange(index..<(index + 2)) }
            return result
        }
        for index in indices {
            guard var value = result[index + 1] as? [String: Any] else { return nil }
            value["isAllowed"] = allowed
            result[index + 1] = value
        }
        return result
    }

}
