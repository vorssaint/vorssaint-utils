// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Locks the Dock's size through its `size-immutable` preference, the switch
/// `defaults write com.apple.dock size-immutable -bool true` flips. The
/// preference itself is the state, so a change made in Terminal shows here
/// too. The app keeps only the setting from before the switch first changed
/// it, so removing the feature puts back what the person had, a lock they set
/// in Terminal included, and leaves a preference the switch never touched alone.
enum DockSizeLock {
    private static let domain = "com.apple.dock" as CFString
    private static let key = "size-immutable" as CFString
    /// Every write goes through this one serial queue, so two writes never
    /// overlap and they finish in the order they were asked for.
    private static let queue = DispatchQueue(label: "com.vorssaint.dock-size-lock", qos: .userInitiated)
    /// A newer request invalidates an older one before its queued work starts.
    private static let requestLock = NSLock()
    private static var latestRequest: UInt64 = 0
    private static var defaults: UserDefaults { .standard }

    static var isLocked: Bool {
        CFPreferencesAppSynchronize(domain)
        return (CFPreferencesCopyAppValue(key, domain) as? NSNumber)?.boolValue == true
    }

    /// A management profile owns the value, so writing it would change nothing.
    static var isManaged: Bool { CFPreferencesAppValueIsForced(key, domain) }

    /// Asks for the lock on or off. Only the latest request is applied: an
    /// older one still queued is skipped, so however quickly requests come,
    /// the Dock ends at the last state asked for and restarts once per change.
    /// `onFailure` runs on the main thread with the state the preference holds,
    /// and only while no newer request has replaced the one that failed.
    static func request(_ locked: Bool, onFailure: ((Bool) -> Void)? = nil) {
        let generation = newRequest()
        queue.async {
            guard generation == currentRequest() else { return }
            let current = isLocked
            guard current != locked else { return }
            if !isManaged, apply(locked, restoring: restoreState ?? current) { return }
            let actual = isLocked
            DispatchQueue.main.async {
                guard generation == currentRequest() else { return }
                onFailure?(actual)
            }
        }
    }

    /// Removing Dock tweaks from the Features hub puts back the setting the
    /// Dock had before the switch first changed it, so no change of the
    /// feature outlives it. Without a saved setting the switch never changed
    /// the preference, and a lock set in Terminal stays. A setting changed back
    /// in Terminal meanwhile already matches and is left as it is. Bindings run
    /// only for an installed feature at launch, so this acts on the removal
    /// itself. Its request also supersedes a change still waiting to be written.
    static func syncWithAvailability() {
        guard !AppFeature.dockTweaks.isAvailable else { return }
        let generation = newRequest()
        queue.async {
            guard generation == currentRequest(), let prior = restoreState else { return }
            // A managed value owns the Dock, so there is nothing to put back.
            guard isLocked != prior, !isManaged else { return setRestoreState(nil) }
            apply(prior, restoring: prior)
        }
    }

    private static func newRequest() -> UInt64 {
        requestLock.lock()
        defer { requestLock.unlock() }
        latestRequest &+= 1
        return latestRequest
    }

    private static func currentRequest() -> UInt64 {
        requestLock.lock()
        defer { requestLock.unlock() }
        return latestRequest
    }

    /// The Dock's setting from before the switch first changed it, saved
    /// exactly while the preference differs from it. Nil when the feature has
    /// nothing to put back.
    private static var restoreState: Bool? {
        defaults.object(forKey: DefaultsKey.dockSizeLockRestore) as? Bool
    }

    private static func setRestoreState(_ locked: Bool?) {
        if let locked {
            defaults.set(locked, forKey: DefaultsKey.dockSizeLockRestore)
        } else {
            defaults.removeObject(forKey: DefaultsKey.dockSizeLockRestore)
        }
    }

    /// Writes `locked` with `prior` saved before the Dock is touched, so a
    /// write cut short still knows what to put back, then keeps it saved only
    /// while the preference differs from it. Runs only on `queue`.
    @discardableResult
    private static func apply(_ locked: Bool, restoring prior: Bool) -> Bool {
        setRestoreState(prior)
        let written = write(locked)
        setRestoreState(isLocked == prior ? nil : prior)
        return written
    }

    /// Writes the preference, removing it when unlocking so the Dock is back
    /// to its default, then restarts the Dock, which reads it only at launch.
    /// Blocks on the restart, so it runs only on `queue`.
    private static func write(_ locked: Bool) -> Bool {
        CFPreferencesSetAppValue(key, locked ? kCFBooleanTrue : nil, domain)
        guard CFPreferencesAppSynchronize(domain) else { return false }
        // A terminated Dock counts as an unexpected exit, so the system
        // starts it again at once.
        return Shell.run("/usr/bin/killall", ["Dock"]).status == 0
    }
}
