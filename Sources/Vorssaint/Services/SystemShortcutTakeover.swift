// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Switches WindowServer symbolic hotkeys off for as long as a Vorssaint
/// feature wants a key macOS would otherwise answer, and gives them back on
/// every exit path. Only ids that are enabled right now are ever touched, and
/// the marker is written before each change so a crash can be repaired at the
/// next launch. Callers decide which ids; this decides how.
enum SystemShortcutTakeover {
    private static let lock = NSLock()
    private static var suppressed: Set<Int32> = SystemShortcutTakeoverSupport.migratedMarker(
        old: UserDefaults.standard.array(forKey: DefaultsKey.switcherNativeHotkeysSuppressed) as? [Int],
        new: UserDefaults.standard.array(forKey: DefaultsKey.systemShortcutsSuppressed) as? [Int])
    static let switcherSource = "switcher"
    private static var wanted: [String: Set<Int32>] = [:]
    private static var claims: [String: GlobalShortcut] = [:]
    private static var takeOverKeys: Set<String> = Set(
        UserDefaults.standard.stringArray(forKey: DefaultsKey.systemShortcutTakeOverKeys) ?? [])
    private static var wakeObserver: NSObjectProtocol?
    private static var preparingForRemoval = false

    /// Raw-id callers (the switcher) say what they want under their own name.
    static func setWanted(_ ids: Set<Int32>, for source: String) {
        lock.lock()
        defer { lock.unlock() }
        if ids.isEmpty { wanted.removeValue(forKey: source) } else { wanted[source] = ids }
        applyLocked(desired: SystemShortcutTakeoverSupport.union(of: wanted))
    }

    /// A feature whose hotkey just registered. Only shortcuts the user chose to
    /// take over resolve to any ids; everything else is a no-op that costs one
    /// dictionary write.
    static func claim(_ storageKey: String, shortcut: GlobalShortcut) {
        lock.lock()
        claims[storageKey] = shortcut
        lock.unlock()
        refresh(storageKey)
    }

    static func release(_ storageKey: String) {
        lock.lock()
        claims.removeValue(forKey: storageKey)
        lock.unlock()
        setWanted([], for: storageKey)
    }

    /// The recorder's choice, kept as a preference so it survives a relaunch.
    static func setTakeOver(_ storageKey: String, _ on: Bool, shortcut: GlobalShortcut? = nil) {
        lock.lock()
        if storageKey == DefaultsKey.commandBarEmojiShortcut {
            // A declarative settings file can change the binding without the recorder.
            // Only the combination shown in the accepted offer may take a key over.
            UserDefaults.standard.set(on ? shortcut?.storageValue : nil, forKey: DefaultsKey.commandBarEmojiApprovedShortcut)
        } else {
            if on { takeOverKeys.insert(storageKey) } else { takeOverKeys.remove(storageKey) }
            UserDefaults.standard.set(takeOverKeys.sorted(), forKey: DefaultsKey.systemShortcutTakeOverKeys)
        }
        lock.unlock()
        refresh(storageKey)
    }

    static func isTakenOver(_ storageKey: String, for shortcut: GlobalShortcut? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return hasAgreement(storageKey, for: shortcut)
    }

    private static func hasAgreement(_ storageKey: String, for shortcut: GlobalShortcut?) -> Bool {
        if storageKey == DefaultsKey.commandBarEmojiShortcut {
            guard let shortcut else { return false }
            return UserDefaults.standard.string(forKey: DefaultsKey.commandBarEmojiApprovedShortcut) == shortcut.storageValue
        }
        return takeOverKeys.contains(storageKey)
    }

    /// What a shortcut field must ask before it decides. A key this service is
    /// holding is missing from the live table's answer, so asking the table
    /// alone tells the row that the combination it took over is free — and the
    /// row saves it as an ordinary key, dropping the opt-in that was keeping it.
    static func conflictsWithMacOS(_ shortcut: GlobalShortcut, for role: GlobalShortcutRole? = nil) -> Bool {
        lock.lock()
        let held = suppressed
        lock.unlock()
        return SystemShortcutTakeoverSupport.conflictsWithMacOS(
            shortcut,
            liveEntries: SymbolicHotKeys.liveEntries(),
            symbolicHotKeys: GlobalShortcut.systemSymbolicHotKeys,
            held: held,
            role: role)
    }

    /// The live table can change under us (System Settings, another app, wake).
    /// Re-resolve every claim; `apply` only writes what actually differs.
    static func reconcile() {
        let keys: [String]
        lock.lock()
        keys = Array(claims.keys)
        lock.unlock()
        for key in keys { refresh(key) }
    }

    private static func refresh(_ storageKey: String) {
        lock.lock()
        let claimed = claims[storageKey]
        let shortcut = hasAgreement(storageKey, for: claimed) ? claimed : nil
        lock.unlock()
        guard let shortcut else {
            setWanted([], for: storageKey)
            return
        }
        // A nil table means the private calls are missing on this macOS, so
        // nothing could have been taken over and nothing needs handing back.
        guard let entries = SymbolicHotKeys.liveEntries() else { return }
        setWanted(SystemShortcutTakeoverSupport.ids(matching: shortcut, in: entries), for: storageKey)
    }

    /// Quit: every key a feature took over goes back, whichever feature held
    /// it. Not every claimant suspends in `applicationWillTerminate`, and the
    /// ones that do should not each have to remember this.
    static func restoreAll() {
        lock.lock()
        defer { lock.unlock() }
        wanted.removeAll()
        claims.removeAll()
        applyLocked(desired: [])
    }

    /// Hold native hotkeys enabled during reset, even if a wake or preference
    /// change arrives while the app waits for a system prompt.
    static func restoreForRemoval() -> Bool {
        lock.withLock {
            preparingForRemoval = true
            applyLocked(desired: [])
            return suppressed.isEmpty
        }
    }

    static func cancelRemoval() {
        lock.withLock {
            guard preparingForRemoval else { return }
            preparingForRemoval = false
            applyLocked(desired: SystemShortcutTakeoverSupport.union(of: wanted))
        }
    }

    /// The transition itself. Callers hold `lock`, so the decision about what
    /// every source wants and the writes that follow are one critical section.
    private static func applyLocked(desired: Set<Int32>) {
        guard let setEnabled = SymbolicHotKeys.setEnabled,
              let isEnabled = SymbolicHotKeys.isEnabled else { return }
        let desired = preparingForRemoval ? [] : desired
        let candidates = desired.union(suppressed)
        let currentlyEnabled = candidates.filter { isEnabled($0) }
        let transition = SystemShortcutTakeoverSupport.transition(
            from: suppressed, to: desired, currentlyEnabled: currentlyEnabled)
        suppressed = SystemShortcutTakeoverSupport.apply(
            transition, owned: suppressed,
            setEnabled: { setEnabled($0, $1) == .success },
            persist: persist)
        observeWake(!suppressed.isEmpty)
    }

    /// Launch only repairs previous ownership. Keep ids a feature will claim
    /// again without toggling them; new suppression waits for its live handler.
    /// The old switcher marker, already absorbed into `suppressed`, is written to
    /// the shared key before it is removed, so a restore that fails here still
    /// has a marker to retry from.
    static func recoverIfNeeded(keeping desired: Set<Int32>) {
        lock.lock()
        defer { lock.unlock() }
        persist(suppressed)
        UserDefaults.standard.removeObject(forKey: DefaultsKey.switcherNativeHotkeysSuppressed)
        guard let setEnabled = SymbolicHotKeys.setEnabled else { return }
        // A feature that claimed before recovery ran (keep-awake registers
        // first) is a source too; keeping only the switcher's ids would give
        // its key back and leave it off.
        let keep = desired.union(SystemShortcutTakeoverSupport.union(of: wanted))
        suppressed = SystemShortcutTakeoverSupport.apply(
            SystemShortcutTakeoverSupport.recoveryTransition(from: suppressed, keeping: keep),
            owned: suppressed,
            setEnabled: { setEnabled($0, $1) == .success },
            persist: persist)
        observeWake(!suppressed.isEmpty)
        // What stayed off for the switcher is held on its behalf until its tap
        // comes up and says so itself. Recorded as its source, or the first
        // claim of the launch resolves what every source wants without those
        // ids and hands them straight back — the flip the keeping exists to
        // avoid. Only ids the marker already owned and that are still off are
        // recorded, so this still takes nothing new — an owned id macOS has
        // since re-enabled is left to the tap; if the tap never starts,
        // `syncWithPreferences` clears the entry and the keys go back as before.
        let isEnabled = SymbolicHotKeys.isEnabled
        let held = desired.intersection(suppressed).filter { isEnabled?($0) != true }
        if !held.isEmpty { wanted[switcherSource] = held }
    }

    /// Wake can leave the live table changed under a claim that is still ours,
    /// so a held key is re-resolved after the switcher's own three seconds, which
    /// keep the two reconciles from racing the WindowServer right after wake.
    /// The observer exists only while some feature holds a key and goes away
    /// when the last one is given back, as the switcher does with its own; a Mac
    /// where nothing was ever taken over never installs it. Callers hold `lock`;
    /// the notification arrives later on the main queue and takes it afresh.
    private static func observeWake(_ holding: Bool) {
        if holding, wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { reconcile() }
                }
        } else if !holding, let observer = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            wakeObserver = nil
        }
    }

    private static func persist(_ ids: Set<Int32>) {
        if ids.isEmpty {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.systemShortcutsSuppressed)
        } else {
            UserDefaults.standard.set(ids.map(Int.init).sorted(), forKey: DefaultsKey.systemShortcutsSuppressed)
        }
    }
}
