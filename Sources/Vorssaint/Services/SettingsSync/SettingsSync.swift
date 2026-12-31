// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CryptoKit
import Darwin
import Foundation
import UniformTypeIdentifiers

/// Settings sync: keeps selected preferences consistent across a person's Macs
/// through a user-selected shared file and an existing folder-sync provider.
///
/// The app provides no transport or account. Each Mac opts in separately, picks
/// its own file and categories, and keeps its own baseline, category choices and
/// onboarding state locally. Sync is off by default and works offline.
///
/// Model: a local baseline records the last file state this Mac reconciled to.
/// On any trigger (a local preference change, or the shared file changing on
/// disk) the service re-reads the file and compares baseline, local and incoming
/// values. Local-only changes are written back; shared-only changes are applied;
/// changes to the same key on both sides are a conflict, kept on both sides and
/// surfaced through a Keep this Mac / Use shared version choice. The file is
/// written atomically with a revision recheck first. A filesystem
/// compare-and-replace is not a distributed lock, so concurrent writes to
/// separate provider replicas are detected where observable (same revision,
/// different write id) and otherwise limited by the provider's conflict copies;
/// this is documented, not hidden.
final class SettingsSync: ObservableObject {
    static let shared = SettingsSync()

    /// The user-selected sync file URL, local to this Mac. nil until chosen.
    @Published private(set) var syncURL: URL?

    /// The categories this Mac has chosen to sync. Local to this Mac.
    @Published private(set) var categories: Set<SettingsSyncSupport.SyncCategory> = []

    /// Whether sync is enabled on this Mac. Local to this Mac.
    @Published private(set) var isEnabled = false

    /// Current sync status, exposed to the UI.
    @Published private(set) var status: Status = .disabled

    enum Status: Equatable {
        case disabled
        /// Sync is on but the file has never been published from this Mac.
        case readyToPublish
        /// A shared file exists; the user must choose to use it or publish.
        case chooseUseOrPublish
        case syncing
        case pendingConflict
        case error(String)
    }

    /// The most recent conflict per key, kept until the user resolves it.
    struct PendingConflict: Identifiable, Equatable {
        let key: String
        let localValue: Any?
        let sharedValue: Any?

        var id: String { key }

        static func == (lhs: PendingConflict, rhs: PendingConflict) -> Bool {
            lhs.key == rhs.key && lhs.localValue as? NSObject == rhs.localValue as? NSObject
                && lhs.sharedValue as? NSObject == rhs.sharedValue as? NSObject
        }
    }

    @Published private(set) var pendingConflicts: [PendingConflict] = []

    enum ConflictChoice { case keepThisMac, useShared }

    /// The file state this Mac last reconciled to. Everything else is measured
    /// against it.
    private var baselineValues: [String: Any] = [:]
    private var baselineRevision = 0
    /// Tombstones that belong to the baseline shared state, kept so a write
    /// based on the baseline carries deletions a stale replica may lack.
    private var baselineDeletions: Set<String> = []

    /// The write this Mac last made, used to recognise our own echo and to
    /// detect a same-revision write by a different Mac.
    private var lastWriteRevision: Int?
    private var lastWriteID: String?

    /// The baseline that was current before our last write, used as the merge
    /// base if a different Mac writes the same revision number we did.
    private var preWriteBaselineValues: [String: Any] = [:]

    /// The complete incoming shared state while conflicts are pending. The
    /// baseline is deliberately rewound for conflicted keys, so a conflict
    /// resolution (or a stale provider replica) must merge against this full
    /// snapshot instead to preserve the other unresolved conflicts' shared side.
    private var pendingShared: SharedState?

    /// "chooseUseOrPublish" or "readyToPublish" until the first explicit choice
    /// lands. Kept independent of `status` so a failed publish cannot drop the
    /// onboarding gate.
    private var pendingOnboardingChoice: String?

    /// While true, local defaults writes are our own application of incoming
    /// values and must not be treated as user changes (feedback-loop guard).
    private var applyingIncoming = false

    private let syncQueue = DispatchQueue(label: "com.vorssaint.utils.settingsSync.sync")
    private let debounceInterval: TimeInterval = 1.5
    private var debounceTimer: Timer?
    private var directoryObserver: DirectoryObserver?
    private var changeToken: NSObjectProtocol?

    private let stateKey = "settingsSync.state"

    private init() {}

    // MARK: - Lifecycle

    /// Enable sync with the given file and categories. Called after the user
    /// completes setup. The file may be new or existing.
    func enable(url: URL, categories: Set<SettingsSyncSupport.SyncCategory>) {
        self.syncURL = url
        self.categories = categories
        self.isEnabled = true
        self.baselineValues = [:]
        self.baselineRevision = 0
        self.baselineDeletions = []
        self.lastWriteRevision = nil
        self.lastWriteID = nil
        self.preWriteBaselineValues = [:]
        self.pendingConflicts = []
        self.pendingShared = nil
        let existingFile = FileManager.default.fileExists(atPath: url.resolvingSymlinksInPath().path)
        self.pendingOnboardingChoice = existingFile ? "chooseUseOrPublish" : "readyToPublish"
        self.status = existingFile ? .chooseUseOrPublish : .readyToPublish
        startWatching(url)
        startObservingLocalChanges()
        persistState()
    }

    /// Disable sync. Stops watching and writing; retains local settings and the
    /// shared file. The selection, destination and onboarding state stay local.
    func disable() {
        isEnabled = false
        stopWatching()
        stopObservingLocalChanges()
        debounceTimer?.invalidate()
        debounceTimer = nil
        pendingConflicts = []
        pendingShared = nil
        pendingOnboardingChoice = nil
        status = .disabled
        persistState()
    }

    /// The onboarding state while the first explicit choice is still pending,
    /// or nil once setup has completed.
    private var onboardingGate: Status? {
        switch pendingOnboardingChoice {
        case "chooseUseOrPublish": return .chooseUseOrPublish
        case "readyToPublish": return .readyToPublish
        default: return nil
        }
    }

    /// The keys sync currently owns, or none when it is off. The launch config
    /// uses this so a stale dotfile can never overwrite a synced preference.
    var syncedKeysIfEnabled: Set<String> {
        isEnabled ? SettingsSyncSupport.keys(for: categories) : []
    }

    /// Change the selected categories while enabled.
    func setCategories(_ newValue: Set<SettingsSyncSupport.SyncCategory>) {
        categories = newValue
        if !pendingConflicts.isEmpty {
            // A conflict for a key in a deselected category no longer has a
            // choice to make: drop it so it cannot keep other categories
            // paused or write the deselected key back to the shared file.
            let allowed = SettingsSyncSupport.keys(for: newValue)
            pendingConflicts.removeAll { !allowed.contains($0.key) }
            if pendingConflicts.isEmpty, status == .pendingConflict {
                status = .syncing
            }
        }
        persistState()
        scheduleSync()
    }

    /// Point sync at a different file. Resets the baseline; the caller drives
    /// the first-use choice afterwards.
    func setURL(_ url: URL) {
        let wasEnabled = isEnabled
        let cats = categories
        stopWatching()
        syncURL = url
        convenienceResetBaseline()
        if wasEnabled {
            let existingFile = FileManager.default.fileExists(atPath: url.resolvingSymlinksInPath().path)
            pendingOnboardingChoice = existingFile ? "chooseUseOrPublish" : "readyToPublish"
            status = existingFile ? .chooseUseOrPublish : .readyToPublish
            startWatching(url)
            startObservingLocalChanges()
        } else {
            categories = cats
        }
        persistState()
    }

    private func convenienceResetBaseline() {
        baselineValues = [:]
        baselineRevision = 0
        baselineDeletions = []
        lastWriteRevision = nil
        lastWriteID = nil
        preWriteBaselineValues = [:]
        pendingConflicts = []
        pendingShared = nil
    }

    /// Restore the local selection and baseline at launch. Cheap: reads
    /// defaults only, then resumes watching and reconciles shortly after.
    func restoreAtLaunch() {
        guard let state = UserDefaults.standard.dictionary(forKey: stateKey) else { return }
        let cats = Set((state["categories"] as? [String] ?? [])
            .compactMap(SettingsSyncSupport.SyncCategory.init(rawValue:)))
        if let path = state["path"] as? String, !path.isEmpty {
            syncURL = URL(fileURLWithPath: path)
        }
        categories = cats
        // The saved selection is restored even while sync is off, so re-enabling
        // keeps the chosen file and categories instead of asking again.
        guard state["enabled"] as? Bool == true, syncURL != nil else {
            isEnabled = false
            status = .disabled
            return
        }
        isEnabled = true
        baselineRevision = min(max(state["baselineRevision"] as? Int ?? 0, 0),
                               SettingsSyncSupport.maximumRevision)
        if let deletions = state["baselineDeletions"] as? [String] {
            baselineDeletions = Set(deletions)
        }
        if let data = state["baseline"] as? Data,
           let values = try? PropertyListSerialization.propertyList(
               from: data, options: [], format: nil) as? [String: Any] {
            baselineValues = values
        }
        if let data = state["preBaseline"] as? Data,
           let values = try? PropertyListSerialization.propertyList(
               from: data, options: [], format: nil) as? [String: Any] {
            preWriteBaselineValues = values
        }
        if let revision = state["lastWriteRevision"] as? Int, revision >= 0 {
            lastWriteRevision = revision
        }
        if let id = state["lastWriteID"] as? String, !id.isEmpty {
            lastWriteID = id
        }
        if let raw = state["conflicts"] as? [[String: Any]] {
            pendingConflicts = raw.compactMap { item in
                guard let key = item["key"] as? String else { return nil }
                let hasLocal = item["hasLocal"] as? Bool ?? false
                let hasShared = item["hasShared"] as? Bool ?? false
                return PendingConflict(key: key,
                                       localValue: hasLocal ? item["local"] : nil,
                                       sharedValue: hasShared ? item["shared"] : nil)
            }
        }
        if let raw = state["pendingShared"] as? [String: Any],
           let revision = raw["revision"] as? Int,
           let data = raw["settings"] as? Data,
           let settings = try? PropertyListSerialization.propertyList(
               from: data, options: [], format: nil) as? [String: Any] {
            pendingShared = SharedState(settings: settings,
                                        deletions: Set(raw["deletions"] as? [String] ?? []),
                                        revision: revision,
                                        writer: raw["writer"] as? String)
        }
        // An onboarding choice made before the app quit stays pending: without
        // it, resuming would sync values the user never chose to use or publish.
        pendingOnboardingChoice = state["pendingChoice"] as? String
        let pendingChoice = pendingOnboardingChoice
        if pendingChoice == "chooseUseOrPublish" {
            status = .chooseUseOrPublish
        } else if pendingChoice == "readyToPublish" {
            status = .readyToPublish
        } else if !pendingConflicts.isEmpty {
            // A conflict that was waiting for the user's choice before the app
            // quit stays pending: resuming into `.syncing` would let the held
            // baseline publish the local side without an explicit decision.
            status = .pendingConflict
        } else {
            status = .syncing
        }
        if let url = syncURL { startWatching(url) }
        startObservingLocalChanges()
        // Only resume automatic reconciliation once setup and conflicts are
        // resolved.
        if status == .syncing { scheduleSync() }
    }

    private func persistState() {
        // Writing our own local state must not look like a user preference
        // change and re-arm the debounce.
        let wasApplying = applyingIncoming
        applyingIncoming = true
        defer { applyingIncoming = wasApplying }
        var state: [String: Any] = [
            "enabled": isEnabled,
            "path": syncURL?.path ?? "",
            "categories": categories.map(\.rawValue),
            "baselineRevision": baselineRevision,
            "baselineDeletions": baselineDeletions.sorted(),
            "lastWriteRevision": lastWriteRevision ?? -1,
            "lastWriteID": lastWriteID ?? "",
        ]
        if let choice = pendingOnboardingChoice {
            state["pendingChoice"] = choice
        }
        if let pending = pendingShared {
            if let data = try? PropertyListSerialization.data(fromPropertyList: pending.settings,
                                                              format: .binary, options: 0) {
                var stored: [String: Any] = ["settings": data,
                                             "deletions": pending.deletions.sorted(),
                                             "revision": pending.revision]
                if let writer = pending.writer { stored["writer"] = writer }
                state["pendingShared"] = stored
            }
        }
        if let data = try? PropertyListSerialization.data(fromPropertyList: baselineValues,
                                                          format: .binary, options: 0) {
            state["baseline"] = data
        }
        if let data = try? PropertyListSerialization.data(fromPropertyList: preWriteBaselineValues,
                                                          format: .binary, options: 0) {
            state["preBaseline"] = data
        }
        if !pendingConflicts.isEmpty {
            state["conflicts"] = pendingConflicts.map { conflict -> [String: Any] in
                var item: [String: Any] = ["key": conflict.key,
                                           "hasLocal": conflict.localValue != nil,
                                           "hasShared": conflict.sharedValue != nil]
                if let local = conflict.localValue { item["local"] = local }
                if let shared = conflict.sharedValue { item["shared"] = shared }
                return item
            }
        }
        UserDefaults.standard.set(state, forKey: stateKey)
    }

    // MARK: - First connection

    /// The user chooses to use the shared file's settings on this Mac. The
    /// shared file wins over local values; a local snapshot is preserved first.
    func useSharedSettings() {
        guard let url = syncURL, isEnabled else { return }
        guard let payload = readPayload(url) else {
            // A failed import keeps the first-choice gate: the user can retry or
            // choose Publish instead of falling through into reconciliation.
            status = onboardingGate ?? .error(SettingsSyncStrings.current.errorUnreadable)
            return
        }
        if SettingsSyncSupport.isFutureVersion(payload) {
            status = onboardingGate ?? .error(SettingsSyncStrings.current.errorFuture)
            return
        }
        // Full envelope validation: a backup plist carries a `settings` key too
        // but a different version key, so it must be rejected, not imported.
        guard let settings = SettingsSyncSupport.sanitizedEnvelope(from: payload) else {
            status = onboardingGate ?? .error(SettingsSyncStrings.current.errorUnreadable)
            return
        }
        preserveLocalSnapshot()
        // Only the categories this Mac chose are taken, even if the file holds
        // more, so an unselected category is never overwritten on this Mac.
        let allowed = SettingsSyncSupport.keys(for: categories)
        let scoped = settings.filter { allowed.contains($0.key) }
        let deletions = SettingsSyncSupport.deletions(from: payload)
            .intersection(allowed)
        let allDeletions = SettingsSyncSupport.deletions(from: payload)
        applyValues(scoped, deleting: deletions)
        // The baseline stays the whole shared file so later merges keep keys
        // from categories this Mac does not select.
        baselineValues = settings
        baselineDeletions = allDeletions
        baselineRevision = SettingsSyncSupport.revision(from: payload) ?? 0
        preWriteBaselineValues = settings
        pendingOnboardingChoice = nil
        pendingShared = nil
        status = .syncing
        persistState()
    }

    /// The user chooses to publish this Mac's settings to the shared file.
    /// A local snapshot is preserved first.
    func publishLocalSettings() {
        guard syncURL != nil, isEnabled else { return }
        preserveLocalSnapshot()
        let current = currentValues()
        let newest = newestKnownShared()
        // Replace only the selected categories with this Mac's values and emit
        // tombstones for selected keys it no longer has; keys from unselected
        // categories in the file are kept.
        var merged = newest.settings
        var deletions = newest.deletions
        for key in SettingsSyncSupport.keys(for: categories) {
            if let value = current[key] {
                merged[key] = value
                deletions.remove(key)
            } else {
                merged.removeValue(forKey: key)
                deletions.insert(key)
            }
        }
        let base = newest.revision
        baselineValues = newest.settings
        baselineDeletions = newest.deletions
        preWriteBaselineValues = newest.settings
        let landed = writeToShared(values: merged, deletions: deletions, baseRevision: base)
        if landed {
            pendingOnboardingChoice = nil
            pendingShared = nil
            status = .syncing
        } else if pendingOnboardingChoice == "chooseUseOrPublish" {
            // A failed first publish keeps the onboarding gate; the user must
            // still make (or retry) the explicit choice.
            status = .chooseUseOrPublish
        } else if pendingOnboardingChoice == "readyToPublish" {
            status = .readyToPublish
        } else {
            status = .error(SettingsSyncStrings.current.errorUnreadable)
        }
        persistState()
    }

    // MARK: - Local change observation

    private func startObservingLocalChanges() {
        guard changeToken == nil else { return }
        changeToken = DefaultsChangeObserver.observe { [weak self] in
            self?.scheduleSync()
        }
    }

    private func stopObservingLocalChanges() {
        if let token = changeToken {
            NotificationCenter.default.removeObserver(token)
            changeToken = nil
        }
    }

    private func scheduleSync() {
        // The directory watcher fires on its own queue, and a Timer only runs
        // on a run loop that is turning; move every trigger to the main thread
        // before arming the debounce.
        if Thread.isMainThread {
            armDebounce()
        } else {
            DispatchQueue.main.async { [weak self] in self?.armDebounce() }
        }
    }

    private func armDebounce() {
        guard isEnabled, !applyingIncoming else { return }
        debounceTimer?.invalidate()
        debounceTimer = Timer.scheduledTimer(withTimeInterval: debounceInterval,
                                             repeats: false) { [weak self] _ in
            self?.synchronize()
        }
    }

    private func startWatching(_ url: URL) {
        directoryObserver?.stop()
        directoryObserver = DirectoryObserver(url: url) { [weak self] in
            self?.directoryChanged()
        }
        directoryObserver?.start()
    }

    /// A watcher installed on an ancestor while the selected directory did not
    /// exist yet re-arms onto the real directory once it appears.
    private func directoryChanged() {
        if let url = syncURL {
            let target = url.deletingLastPathComponent().path
            if directoryObserver?.watchedPath != target {
                startWatching(url)
            }
        }
        scheduleSync()
    }

    private func stopWatching() {
        directoryObserver?.stop()
        directoryObserver = nil
    }

    // MARK: - Synchronize

    /// Reconcile local values with the shared file. Called on a local change or
    /// when the shared file changes on disk.
    func synchronize() {
        guard isEnabled, let url = syncURL else { return }
        // Before the first explicit choice, do nothing automatically, however
        // the status got here (a failed shared import must not fall through).
        guard pendingOnboardingChoice == nil else { return }
        switch status {
        case .syncing, .error:
            break
        case .disabled, .readyToPublish, .chooseUseOrPublish, .pendingConflict:
            // While a conflict waits for the user's choice, never reconcile:
            // an observer tick or a relaunch must not turn the local side into
            // a one-sided edit and publish it over the shared version.
            return
        }

        let current = currentValues()

        guard let payload = readPayload(url) else {
            // A brand-new file is created only by an explicit publish. On a
            // resumed setup the file may simply not have arrived from the
            // provider yet: pause without touching local state and let the
            // directory watcher retry when it appears.
            if status == .readyToPublish { return }
            status = .error(SettingsSyncStrings.current.errorUnreadable)
            return
        }

        if SettingsSyncSupport.isFutureVersion(payload) {
            status = .error(SettingsSyncStrings.current.errorFuture)
            return
        }
        guard let incoming = SettingsSyncSupport.sanitizedEnvelope(from: payload) else {
            status = .error(SettingsSyncStrings.current.errorUnreadable)
            return
        }

        let incomingRevision = SettingsSyncSupport.revision(from: payload) ?? 0
        let incomingDeletions = SettingsSyncSupport.deletions(from: payload)
        let incomingWriter = SettingsSyncSupport.writer(from: payload)

        let mergeBase: [String: Any]
        if isEchoOfOurWrite(payload: payload) {
            // Our own write echoed back: confirm it, then push any edits made
            // since that write (the local-change trigger lands here).
            baselineRevision = incomingRevision
            pushLocalChanges(current: current, revision: incomingRevision)
            return
        } else if incomingRevision == lastWriteRevision {
            // A different Mac wrote the same revision number we did, without
            // seeing our write (concurrent provider replicas). Use the
            // pre-write baseline as the merge base so the divergence surfaces
            // as a conflict rather than a silent overwrite.
            mergeBase = preWriteBaselineValues
        } else if incomingRevision < baselineRevision {
            // An older replica arrived later; keep our newer state, but still
            // push any local-only changes on top of it.
            pushLocalChanges(current: current, revision: baselineRevision)
            return
        } else {
            mergeBase = baselineValues
        }

        reconcile(incoming: incoming,
                  deletions: incomingDeletions,
                  current: current,
                  incomingRevision: incomingRevision,
                  mergeBase: mergeBase,
                  incomingWriter: incomingWriter)
    }

    /// Whether a payload is the write this Mac made, recognised by the write id
    /// stored in the writer field.
    private func isEchoOfOurWrite(payload: [String: Any]) -> Bool {
        guard let id = lastWriteID,
              let writer = SettingsSyncSupport.writer(from: payload) else { return false }
        return writer.hasSuffix("#\(id)")
    }

    private func reconcile(incoming: [String: Any],
                           deletions: Set<String>,
                           current: [String: Any],
                           incomingRevision: Int,
                           mergeBase: [String: Any],
                           incomingWriter: String?) {
        var decisions: [String: SettingsSyncSupport.KeyDecision] = [:]
        var conflicts: [PendingConflict] = []

        for key in SettingsSyncSupport.keys(for: categories) {
            let base = mergeBase[key]
            let local = current[key]
            let shared = incoming[key]
            let decision = SettingsSyncSupport.decision(
                for: key,
                baseline: base,
                local: local,
                incoming: shared,
                baselineHadKey: base != nil,
                sharedHadKey: shared != nil,
                sharedDeleted: deletions.contains(key))
            decisions[key] = decision
            if case let .conflict(local: l, shared: s) = decision {
                conflicts.append(PendingConflict(key: key, localValue: l, sharedValue: s))
            }
        }

        // Apply shared-side decisions locally; collect local-side pushes.
        var toPush: [String: Any?] = [:]
        applyingIncoming = true
        for (key, decision) in decisions {
            switch decision {
            case .useShared(let value):
                setValue(value, for: key)
            case .delete:
                setValue(nil, for: key)
            case .keepLocal(let value):
                toPush[key] = value
            case .agree, .agreeAbsent, .conflict:
                break
            }
        }
        applyingIncoming = false

        // New baseline: shared file state with local-only pushes layered on.
        var newBaseline = incoming
        for (key, value) in toPush {
            if let value { newBaseline[key] = value } else { newBaseline.removeValue(forKey: key) }
        }

        if !conflicts.isEmpty {
            // Keep the pre-conflict baseline for the affected keys. Advancing
            // it to the incoming value would make the local value look like a
            // one-sided edit on the next observer tick or after a relaunch,
            // publishing it without the user's choice.
            pendingConflicts = conflicts
            status = .pendingConflict
            let held = SettingsSyncSupport.baselineHoldingConflicts(
                incoming: incoming,
                mergeBase: mergeBase,
                conflictKeys: Set(conflicts.map(\.key)))
            baselineValues = held
            baselineDeletions = deletions.filter { held[$0] == nil }
            baselineRevision = incomingRevision
            preWriteBaselineValues = mergeBase
            pendingShared = SharedState(settings: incoming,
                                        deletions: deletions,
                                        revision: incomingRevision,
                                        writer: incomingWriter)
            persistState()
            return
        }
        pendingShared = nil

        if !toPush.isEmpty {
            // Carry incoming deletion tombstones forward (minus keys present
            // again) plus any new local deletions, so a third Mac cannot treat
            // a deleted key as merely omitted and keep its old value.
            let localDeletions = Set(toPush.compactMap { $0.value == nil ? $0.key : nil })
            let mergedDeletions = SettingsSyncSupport.carriedDeletions(
                incoming: deletions,
                newlyDeleted: localDeletions,
                presentKeys: Set(newBaseline.keys))
            // The incoming shared state is the merge base for this write (and
            // for a concurrent same-revision write): record it before writing
            // so writeToShared's pre-write snapshot is not the older baseline.
            baselineValues = incoming
            baselineDeletions = deletions
            baselineRevision = incomingRevision
            preWriteBaselineValues = incoming
            // writeToShared advances the baseline only when it lands; a
            // revision recheck that aborts leaves this reconciled baseline so
            // the next pass merges instead of losing the push.
            writeToShared(values: newBaseline, deletions: mergedDeletions,
                          baseRevision: incomingRevision)
        } else {
            baselineValues = newBaseline
            baselineDeletions = deletions.filter { newBaseline[$0] == nil }
            baselineRevision = incomingRevision
            preWriteBaselineValues = mergeBase
            status = .syncing
        }
        persistState()
    }

    /// Push local-only differences against the baseline to the shared file.
    private func pushLocalChanges(current: [String: Any], revision: Int) {
        var changed: [String: Any?] = [:]
        for key in SettingsSyncSupport.keys(for: categories) {
            if !SettingsSyncSupport.same(current[key], baselineValues[key], key: key) {
                changed[key] = current[key]
            }
        }
        guard !changed.isEmpty else { status = .syncing; return }
        // Merge into the newest shared state this Mac knows: if the file on disk
        // is a stale replica (older than the accepted baseline), basing the
        // rewrite on it would drop newer shared values or tombstones.
        let newest = newestKnownShared()
        var merged = newest.settings
        var deletions = newest.deletions
        for (key, value) in changed {
            if let value { merged[key] = value; deletions.remove(key) }
            else { merged.removeValue(forKey: key); deletions.insert(key) }
        }
        // The newest shared state is the merge base of this write (and of any
        // concurrent same-revision write), not whatever stale file is on disk.
        baselineValues = newest.settings
        baselineDeletions = newest.deletions
        status = writeToShared(values: merged, deletions: deletions, baseRevision: revision)
            ? .syncing : status
    }

    // MARK: - Conflict resolution

    func resolveConflict(key: String, choice: ConflictChoice) {
        guard let index = pendingConflicts.firstIndex(where: { $0.key == key }) else { return }
        let conflict = pendingConflicts.remove(at: index)

        switch choice {
        case .keepThisMac:
            // Keep the local value and publish it, overriding the shared side.
            // Read the current default rather than the value captured when the
            // conflict was detected: the user may have edited the key again
            // while the prompt was waiting, and that newer edit is what they
            // chose to keep.
            let localNow = UserDefaults.standard.object(forKey: key)
            let newest = newestKnownShared()
            var merged = newest.settings
            var deletions = newest.deletions
            if let localNow {
                merged[key] = localNow
                deletions.remove(key)
            } else {
                merged.removeValue(forKey: key)
                deletions.insert(key)
            }
            baselineValues = newest.settings
            baselineDeletions = newest.deletions
            writeToShared(values: merged, deletions: deletions, baseRevision: baselineRevision)
        case .useShared:
            // Apply the shared version locally; it is already the shared file's
            // state, so the baseline simply adopts it.
            if let shared = conflict.sharedValue {
                setValue(shared, for: key)
                baselineValues[key] = shared
                baselineDeletions.remove(key)
            } else {
                setValue(nil, for: key)
                baselineValues.removeValue(forKey: key)
                // Adopting the shared deletion keeps its tombstone in the
                // baseline, so a later write based on the baseline still
                // carries it to peers behind a stale replica.
                baselineDeletions.insert(key)
            }
        }

        if pendingConflicts.isEmpty {
            pendingShared = nil
            status = .syncing
            // Flush any local-only changes held while the conflict was open.
            scheduleSync()
        } else {
            status = .pendingConflict
        }
        persistState()
    }

    // MARK: - Applying values

    private func applyValues(_ values: [String: Any], deleting deletions: Set<String>) {
        applyingIncoming = true
        for (key, value) in values where SettingsSyncSupport.portableKeys.contains(key) {
            UserDefaults.standard.set(value, forKey: key)
        }
        for key in deletions { UserDefaults.standard.removeObject(forKey: key) }
        applyingIncoming = false
        for key in values.keys { refreshAppearanceController(for: key) }
        for key in deletions { refreshAppearanceController(for: key) }
    }

    private func setValue(_ value: Any?, for key: String) {
        if let value { UserDefaults.standard.set(value, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
        refreshAppearanceController(for: key)
    }

    /// `AppAppearanceController` caches appearance and Liquid Glass values in
    /// `@Published` properties and applies the app appearance itself; writing
    /// the defaults alone leaves windows and Settings showing the old values.
    /// Push the newly applied values through the live controller so the change
    /// is visible during the session.
    private func refreshAppearanceController(for key: String) {
        guard key == DefaultsKey.appearance
            || key == DefaultsKey.liquidGlassEnabled
            || key == DefaultsKey.notchLiquidGlassEnabled,
            NSApp != nil
        else { return }
        let defaults = UserDefaults.standard
        let controller = AppAppearanceController.shared
        // The controller writes the same values back to defaults; suppress the
        // observer so that echo does not arm another sync pass.
        let wasApplying = applyingIncoming
        applyingIncoming = true
        defer { applyingIncoming = wasApplying }
        switch key {
        case DefaultsKey.appearance:
            let value = AppAppearance.sanitized(defaults.string(forKey: DefaultsKey.appearance))
            if controller.appearance != value { controller.appearance = value }
        case DefaultsKey.liquidGlassEnabled:
            let value = defaults.bool(forKey: DefaultsKey.liquidGlassEnabled)
            if controller.liquidGlassEnabled != value { controller.liquidGlassEnabled = value }
        case DefaultsKey.notchLiquidGlassEnabled:
            let value = defaults.bool(forKey: DefaultsKey.notchLiquidGlassEnabled)
            if controller.notchLiquidGlassEnabled != value { controller.notchLiquidGlassEnabled = value }
        default:
            break
        }
    }

    // MARK: - Reading current values

    private func currentValues() -> [String: Any] {
        let defaults = UserDefaults.standard
        var result: [String: Any] = [:]
        for key in SettingsSyncSupport.keys(for: categories) {
            if let value = defaults.object(forKey: key) { result[key] = value }
        }
        return result
    }

    // MARK: - Writing

    /// Write a full set of values plus deletions to the shared file atomically.
    /// Re-reads the current revision first and aborts if it moved unexpectedly.
    @discardableResult
    private func writeToShared(values: [String: Any], deletions: Set<String>, baseRevision: Int) -> Bool {
        guard let url = syncURL else { return false }
        var wrote = false
        syncQueue.sync {
            // Revision recheck: only write if the file has not advanced past our
            // base since we last read it (an out-of-band write would be merged
            // on the next reconcile instead).
            // Clamp revisions to the accepted range so a crafted or damaged
            // file can never trap the counter. A revision at the terminal value
            // cannot be advanced: refuse the write instead of reusing the same
            // number, which would stop replicas ordering later writes.
            let ceiling = SettingsSyncSupport.maximumRevision
            var fileRevision = 0
            if let existing = readPayload(url) {
                if let revision = SettingsSyncSupport.revision(from: existing) {
                    fileRevision = min(max(revision, 0), ceiling)
                }
                if fileRevision > (lastWriteRevision ?? 0), fileRevision > baseRevision {
                    // Someone else advanced the file; do not clobber it. The
                    // caller leaves its baseline untouched and a later
                    // reconcile merges the incoming change instead.
                    return
                }
            }
            let baseClamped = min(max(baseRevision, 0), ceiling)
            let top = max(fileRevision, baseClamped)
            guard top < SettingsSyncSupport.maximumRevision else {
                status = .error(SettingsSyncStrings.current.errorUnreadable)
                return
            }
            let newRevision = top + 1
            let writeID = UUID().uuidString
            preWriteBaselineValues = baselineValues

            let payload = SettingsSyncSupport.envelope(
                appVersion: AppInfo.version,
                writer: "\(SettingsSyncSupport.writerIdentifier)#\(writeID)",
                revision: newRevision,
                baseRevision: baseRevision,
                categories: categories,
                deletions: deletions,
                settings: values)

            guard let data = try? PropertyListSerialization.data(fromPropertyList: payload,
                                                                 format: .xml,
                                                                 options: 0) else { return }
            if stageAndReplace(data: data, at: url) {
                lastWriteRevision = newRevision
                lastWriteID = writeID
                baselineRevision = newRevision
                baselineValues = values
                baselineDeletions = deletions
                wrote = true
                persistState()
            }
        }
        return wrote
    }

    // MARK: - Atomic staged write

    private func stageAndReplace(data: Data, at url: URL) -> Bool {
        let target = url.resolvingSymlinksInPath()
        let directory = target.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: directory,
                                                    withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let staging = try FileManager.default.url(for: .itemReplacementDirectory,
                                                      in: .userDomainMask,
                                                      appropriateFor: directory,
                                                      create: true)
            defer { try? FileManager.default.removeItem(at: staging) }
            let staged = staging.appendingPathComponent("settings.plist")
            let fd = open(staged.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard fd >= 0 else { return false }

            var info = stat()
            var volume = statfs()
            var hasACL: Int32 = 0
            guard let security = filesec_init() else { close(fd); return false }
            defer { filesec_free(security) }
            guard fstatx_np(fd, &info, security) == 0,
                  info.st_uid == geteuid(),
                  info.st_mode & 0o7777 & ~0o600 == 0,
                  info.st_mode & 0o400 != 0,
                  filesec_query_property(security, FILESEC_ACL, &hasACL) == 0,
                  hasACL == 0,
                  fstatfs(fd, &volume) == 0,
                  volume.f_flags & UInt32(MNT_IGNORE_OWNERSHIP) == 0
            else { close(fd); return false }

            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()

            if FileManager.default.fileExists(atPath: target.path) {
                _ = try FileManager.default.replaceItemAt(target, withItemAt: staged,
                                                          backupItemName: nil,
                                                          options: .usingNewMetadataOnly)
            } else {
                try FileManager.default.moveItem(at: staged, to: target)
            }
            return true
        } catch {
            status = .error(error.localizedDescription)
            return false
        }
    }

    // MARK: - Reading

    private func readPayload(_ url: URL) -> [String: Any]? {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let target = url.resolvingSymlinksInPath()
        guard (try? target.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              let data = try? Data(contentsOf: target),
              let payload = try? PropertyListSerialization.propertyList(from: data,
                                                                        options: [],
                                                                        format: nil) as? [String: Any]
        else { return nil }
        return payload
    }

    /// A stable fingerprint of a set of portable values, for change detection.
    private func fingerprint(_ values: [String: Any]) -> String {
        var hasher = SHA256()
        for key in values.keys.sorted() {
            hasher.update(data: Data(key.utf8))
            hasher.update(data: Data("\u{0}".utf8))
            if let data = try? PropertyListSerialization.data(
                fromPropertyList: [values[key] as Any], format: .binary, options: 0) {
                hasher.update(data: data)
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Local snapshot

    private func preserveLocalSnapshot() {
        let key = snapshotKey()
        let snapshot = currentValues()
        UserDefaults.standard.set(snapshot, forKey: key)
        // Record which keys the snapshot covers so a category added later is
        // never mistaken for a key that was absent when the snapshot was taken.
        UserDefaults.standard.set(SettingsSyncSupport.keys(for: categories).sorted(),
                                  forKey: key + ".coverage")
    }

    func restoreLocalSnapshot() -> [String: Any]? {
        UserDefaults.standard.dictionary(forKey: snapshotKey())
    }

    /// Whether a pre-sync snapshot exists to restore.
    var hasLocalSnapshot: Bool {
        UserDefaults.standard.dictionary(forKey: snapshotKey()) != nil
    }

    /// Put this Mac's pre-sync values back. The baseline is left as the shared
    /// state, so the restored values are then offered to the file as local
    /// changes (or surface as conflicts) instead of being silently kept.
    @discardableResult
    func restoreSnapshot() -> Bool {
        guard let snapshot = restoreLocalSnapshot() else { return false }
        // Clear only the keys the snapshot actually covered. A snapshot taken
        // before a category was added says nothing about that category's keys.
        let recorded = Set(UserDefaults.standard.stringArray(forKey: snapshotKey() + ".coverage") ?? [])
        let covered = recorded.isEmpty ? Set(snapshot.keys) : recorded
        applyingIncoming = true
        // The snapshot is sparse: a covered key that was absent before syncing
        // (such as unset snippets) must be removed again, not left holding the
        // imported value, or restoring would not bring back the pre-sync state.
        for key in covered where snapshot[key] == nil {
            UserDefaults.standard.removeObject(forKey: key)
        }
        for (key, value) in snapshot where covered.contains(key) {
            UserDefaults.standard.set(value, forKey: key)
        }
        applyingIncoming = false
        for key in covered { refreshAppearanceController(for: key) }
        scheduleSync()
        return true
    }

    /// A complete shared-file state: settings across every category and the
    /// tombstones that go with them.
    private struct SharedState {
        var settings: [String: Any]
        var deletions: Set<String>
        var revision: Int
        var writer: String?
    }

    /// The newest shared state this Mac knows about. A readable file at or
    /// beyond the accepted baseline wins; otherwise (a missing or stale provider
    /// replica) the baseline is used so a merge cannot drop newer shared values
    /// or tombstones.
    private func newestKnownShared() -> SharedState {
        var best = SharedState(settings: baselineValues,
                               deletions: baselineDeletions,
                               revision: baselineRevision,
                               writer: nil)
        // While conflicts are pending the baseline is rewound for the
        // conflicting keys; prefer the full incoming snapshot recorded then.
        if let pending = pendingShared, pending.revision >= best.revision {
            best = pending
        }
        if let url = syncURL, let payload = readPayload(url),
           SettingsSyncSupport.revisionIsUsable(payload),
           let fileRevision = SettingsSyncSupport.revision(from: payload),
           fileRevision >= best.revision,
           let settings = SettingsSyncSupport.sanitizedEnvelope(from: payload) {
            let fileWriter = SettingsSyncSupport.writer(from: payload)
            // A different provider replica at the same revision as the pending
            // snapshot must not replace it: doing so would drop unconflicted
            // changes from the original snapshot when a conflict is resolved.
            let rivalAtPendingRevision = pendingShared.map {
                fileRevision == $0.revision && fileWriter != $0.writer
            } ?? false
            if !rivalAtPendingRevision {
                best = SharedState(settings: settings,
                                   deletions: SettingsSyncSupport.deletions(from: payload),
                                   revision: fileRevision,
                                   writer: fileWriter)
            }
        }
        return best
    }

    private func snapshotKey() -> String {
        "settingsSync.snapshot.\(syncURL?.path ?? "none")"
    }
}

// MARK: - Directory observation

/// Watches the parent directory of the sync file so atomic replacement,
/// deletion, provider downloads and re-created files are all noticed.
final class DirectoryObserver {
    private let url: URL
    private let handler: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private let queue = DispatchQueue(label: "com.vorssaint.utils.settingsSync.directory")

    /// The directory actually being watched. It may be an ancestor of the
    /// selected file's directory while that directory does not exist yet.
    private(set) var watchedPath: String?

    init(url: URL, handler: @escaping () -> Void) {
        self.url = url
        self.handler = handler
    }

    func start() {
        // A provider folder may not exist yet (or be temporarily unavailable).
        // Watch the nearest existing ancestor so creating the missing folders
        // still produces an event and the caller can re-arm on the real path.
        var directory = url.deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: directory.path),
              directory.path != "/" {
            directory = directory.deletingLastPathComponent()
        }
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return }
        watchedPath = directory.path
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                               eventMask: .write,
                                                               queue: queue)
        source.setEventHandler { [weak self] in
            DispatchQueue.main.async { self?.handler() }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
    }
}
