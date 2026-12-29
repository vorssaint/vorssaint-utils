// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Pure logic for settings sync across Macs through a user-selected shared file
/// and an existing folder-sync provider (iCloud Drive, Dropbox, Syncthing, git).
/// The app provides no transport or account of its own.
///
/// The sync file carries a separately versioned envelope so the sync format can
/// evolve independently of the backup format. Each Mac keeps a local baseline of
/// the last successfully applied common revision and compares baseline, local and
/// incoming values. Changes that happened on only one side flow through; changes
/// to the same key on both sides are a conflict, kept on both sides and presented
/// through a Keep this Mac / Use shared version choice.
enum SettingsSyncSupport {
    /// The sync envelope's schema version. Bump when the envelope shape or the
    /// category allowlist changes in a way older clients cannot safely read.
    static let envelopeVersion = 1

    /// Keys written into the sync envelope, distinct from the backup keys so a
    /// backup file is never mistaken for a sync file and vice versa.
    static let formatVersionKey = "vorssaintSyncVersion"
    static let appVersionKey = "vorssaintSyncAppVersion"
    static let writerKey = "vorssaintSyncWriter"
    static let revisionKey = "vorssaintSyncRevision"
    static let baseRevisionKey = "vorssaintSyncBaseRevision"
    static let categoriesKey = "vorssaintSyncCategories"
    static let deletionsKey = "vorssaintSyncDeletions"
    static let settingsKey = "settings"

    /// A writer stamps each file it writes with its bundle identifier so a
    /// different app version (or a different app entirely) can be detected.
    static var writerIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.vorssaint.utils"
    }

    /// Categories the user may choose to sync. Membership is an explicit,
    /// reviewed allowlist within the existing portability rules. Snippets are
    /// sensitive and require separate consent.
    enum SyncCategory: String, CaseIterable, Codable, Sendable {
        case shortcuts
        case windowLayout
        case appearance
        case snippets

        /// The localized name shown in the category picker.
        var localizationKey: String { "syncCategory.\(rawValue)" }
    }

    /// Which registered preference keys each category carries. Machine-specific
    /// state is excluded by construction; the allowlist is reviewed against
    /// `SettingsBackupSupport.machineStateKeys`.
    static func keys(for category: SyncCategory) -> Set<String> {
        switch category {
        case .shortcuts:
            return [
                DefaultsKey.hotkeyEnabled,
                DefaultsKey.keepAwakeShortcut,
                DefaultsKey.shelfShortcut,
                DefaultsKey.switcherShortcut,
                DefaultsKey.switcherWindowShortcut,
                DefaultsKey.switcherAllWindowsShortcut,
                DefaultsKey.soundOutputSwitcherShortcut,
                DefaultsKey.finderRenameShortcut,
                DefaultsKey.systemShortcutTakeOverKeys,
                DefaultsKey.superKeySource,
                DefaultsKey.superKeyModifiers,
                DefaultsKey.superKeySoloAction,
            ]
        case .windowLayout:
            return [
                DefaultsKey.dockPreviewEnabled,
                DefaultsKey.dockPreviewBackgroundOpacity,
                DefaultsKey.dockPreviewOpenDelay,
                DefaultsKey.dockPreviewKeepDockVisible,
                DefaultsKey.dockClickMinimize,
                DefaultsKey.dockClickHide,
                DefaultsKey.dockClickCycleWindows,
                DefaultsKey.spacesOrderEnabled,
                DefaultsKey.middleClickEnabled,
                DefaultsKey.middleClickTapFingers,
                DefaultsKey.previewSize,
                DefaultsKey.switcherPreviewSize,
                DefaultsKey.windowLayoutIgnoredApps,
                DefaultsKey.windowPreviewExcludedApps,
                DefaultsKey.switcherPreviewExcludedApps,
            ]
        case .appearance:
            return [
                DefaultsKey.appearance,
                DefaultsKey.liquidGlassEnabled,
                DefaultsKey.notchLiquidGlassEnabled,
                DefaultsKey.clamshellPreferred,
                DefaultsKey.dimScreenOnLidClose,
                DefaultsKey.showCountdown,
                DefaultsKey.menuBarCPU,
                DefaultsKey.menuBarGPU,
                DefaultsKey.menuBarMemory,
                DefaultsKey.menuBarNetwork,
                DefaultsKey.menuBarBattery,
                DefaultsKey.menuBarPower,
            ]
        case .snippets:
            return [
                DefaultsKey.textSnippets,
            ]
        }
    }

    /// Every key the sync file may carry, the union of all categories.
    static var portableKeys: Set<String> {
        SyncCategory.allCases.reduce(into: Set<String>()) { $0.formUnion(keys(for: $1)) }
    }

    /// The keys a given set of categories carries.
    static func keys(for categories: Set<SyncCategory>) -> Set<String> {
        categories.reduce(into: Set<String>()) { $0.formUnion(keys(for: $1)) }
    }

    /// Never synced, even though they may be portable in a backup: credentials,
    /// Keychain items, clipboard or Shelf contents, permission grants,
    /// security-scoped bookmarks, local paths, device identifiers, transient
    /// state, machine-specific recovery state. The category allowlists above
    /// are the real gate; this set documents the exclusions that were reviewed
    /// against `SettingsBackupSupport.machineStateKeys` and is asserted in the
    /// tests so a future allowlist change cannot quietly pull one in.
    static let neverSyncedKeys: Set<String> = [
        DefaultsKey.notchAgentsCodexProfiles,
        DefaultsKey.notchAgentsClaudeProfile,
        DefaultsKey.displaysSwitchedOff,
        DefaultsKey.displaysSwitchedOffFingerprints,
        DefaultsKey.commandBarFileScopes,
        DefaultsKey.notchDownloadsFolderBookmark,
        DefaultsKey.wallpaperOwnBookmarks,
        DefaultsKey.recorderSaveFolder,
        DefaultsKey.screenshotSaveFolder,
        DefaultsKey.micMuteSavedVolumes,
        DefaultsKey.micMuteMutedDevices,
        DefaultsKey.fanControlResumeConfiguration,
        DefaultsKey.brightnessDDCWriteOnlyPaths,
    ]

    /// The envelope a writer stores: schema version, app version, writer,
    /// revision, base revision, category membership, explicit deletions and
    /// portable values.
    static func envelope(appVersion: String,
                         writer: String = writerIdentifier,
                         revision: Int,
                         baseRevision: Int,
                         categories: Set<SyncCategory>,
                         deletions: Set<String> = [],
                         settings: [String: Any]) -> [String: Any] {
        [
            formatVersionKey: envelopeVersion,
            appVersionKey: appVersion,
            writerKey: writer,
            revisionKey: revision,
            baseRevisionKey: baseRevision,
            categoriesKey: categories.sorted { $0.rawValue < $1.rawValue }.map { $0.rawValue },
            deletionsKey: deletions.sorted(),
            settingsKey: settings,
        ]
    }

    /// Builds an envelope from raw values, keeping only portable keys.
    static func envelope(appVersion: String,
                         writer: String = writerIdentifier,
                         revision: Int,
                         baseRevision: Int,
                         categories: Set<SyncCategory>,
                         valueFor: (String) -> Any?) -> [String: Any] {
        var settings: [String: Any] = [:]
        for key in portableKeys {
            if let value = valueFor(key) {
                settings[key] = value
            }
        }
        return envelope(appVersion: appVersion, writer: writer, revision: revision,
                        baseRevision: baseRevision, categories: categories, settings: settings)
    }

    /// Validates an incoming envelope and returns only the keys this build
    /// knows and exports. Unknown, renamed or never-exported keys are dropped.
    /// Returns nil for a file that is not a Vorssaint sync file or a future
    /// version this build cannot safely read.
    static func sanitizedEnvelope(from payload: [String: Any]) -> [String: Any]? {
        guard let version = formatVersion(from: payload),
              version >= 1, version <= envelopeVersion,
              revisionIsUsable(payload),
              payload[settingsKey] is [String: Any]
        else { return nil }
        return sanitizedSettings(from: payload)
    }

    /// The largest revision this build will accept. Two values are reserved:
    /// `maximumRevision` itself cannot be advanced (a write is refused as
    /// exhausted rather than reusing the same number), and anything above it
    /// could overflow, so such a file is rejected outright.
    static let maximumRevision = Int.max - 2

    /// Whether the envelope's revisions are present, non-negative and leave
    /// room to increment.
    static func revisionIsUsable(_ payload: [String: Any]) -> Bool {
        guard let revision = revision(from: payload),
              revision >= 0, revision <= maximumRevision
        else { return false }
        if let base = baseRevision(from: payload),
           base < 0 || base > maximumRevision {
            return false
        }
        return true
    }

    /// Whether the payload declares a future, unreadable schema version.
    static func isFutureVersion(_ payload: [String: Any]) -> Bool {
        guard let version = formatVersion(from: payload) else { return false }
        return version > envelopeVersion
    }

    /// Returns only the portable, well-shaped settings from a payload.
    static func sanitizedSettings(from payload: [String: Any]) -> [String: Any]? {
        guard let settings = payload[settingsKey] as? [String: Any] else { return nil }
        let allowed = portableKeys
        return settings.filter { allowed.contains($0.key) && valueLooksRight($0.key, $0.value) }
    }

    static func formatVersion(from payload: [String: Any]) -> Int? {
        if let intValue = payload[formatVersionKey] as? Int {
            return intValue
        }
        if let number = payload[formatVersionKey] as? NSNumber {
            return number.intValue
        }
        if let string = payload[formatVersionKey] as? String,
           let intValue = Int(string.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return intValue
        }
        return nil
    }

    /// The categories recorded in an envelope, or nil when the key is absent.
    static func categories(from payload: [String: Any]) -> [SyncCategory]? {
        guard let raw = payload[categoriesKey] as? [String] else { return nil }
        return raw.compactMap(SyncCategory.init(rawValue:))
    }

    /// The revision recorded in an envelope, or nil when absent.
    static func revision(from payload: [String: Any]) -> Int? {
        (payload[revisionKey] as? NSNumber)?.intValue
    }

    /// The base revision recorded in an envelope, or nil when absent.
    static func baseRevision(from payload: [String: Any]) -> Int? {
        (payload[baseRevisionKey] as? NSNumber)?.intValue
    }

    /// The writer identifier recorded in an envelope, or nil when absent.
    static func writer(from payload: [String: Any]) -> String? {
        payload[writerKey] as? String
    }

    /// The keys an envelope explicitly deletes.
    static func deletions(from payload: [String: Any]) -> Set<String> {
        Set((payload[deletionsKey] as? [String]) ?? [])
    }

    /// Whether a value looks like the setting it claims to be, using the
    /// registered defaults as the shape gate. Wrong-shaped values are dropped
    /// rather than written back.
    static func valueLooksRight(_ key: String, _ value: Any) -> Bool {
        // Allowlisted keys without a registered default still have a known
        // stored shape; validate them explicitly so a wrong-typed value from a
        // hand-edited or foreign file cannot replace a working local value.
        switch key {
        case DefaultsKey.textSnippets:
            guard let data = value as? Data else { return false }
            return (try? JSONDecoder().decode([TextSnippet].self, from: data)) != nil
        case DefaultsKey.systemShortcutTakeOverKeys:
            return value is [String]
        case DefaultsKey.menuBarCPU, DefaultsKey.menuBarGPU, DefaultsKey.menuBarMemory,
             DefaultsKey.menuBarNetwork, DefaultsKey.menuBarBattery, DefaultsKey.menuBarPower:
            return isBoolean(value)
        default:
            break
        }
        guard let expected = Defaults.registeredDefaults[key] else {
            return true
        }
        switch expected {
        case is Bool: return isBoolean(value)
        case is Int: return isInteger(value)
        case is Double: return isNumber(value)
        case is String: return value is String
        case is [String]: return value is [String]
        case is [String: String]: return value is [String: String]
        case is [Any]: return value is [Any]
        case is [String: Any]: return value is [String: Any]
        default: return true
        }
    }

    private static func number(_ value: Any) -> NSNumber? {
        value as? NSNumber
    }

    private static func isBoolean(_ value: Any) -> Bool {
        guard let value = number(value) else { return false }
        return CFGetTypeID(value) == CFBooleanGetTypeID()
    }

    private static func isInteger(_ value: Any) -> Bool {
        guard let value = number(value), CFGetTypeID(value) != CFBooleanGetTypeID() else {
            return false
        }
        return !CFNumberIsFloatType(unsafeBitCast(value, to: CFNumber.self))
    }

    private static func isNumber(_ value: Any) -> Bool {
        guard let value = number(value), CFGetTypeID(value) != CFBooleanGetTypeID() else {
            return false
        }
        return value.doubleValue.isFinite
    }

    /// The result of comparing baseline, local and incoming values for one key.
    enum KeyDecision: Equatable {
        /// Both sides agree (or the key is untouched), and the value is present.
        case agree
        /// Both sides agree the key is absent.
        case agreeAbsent
        /// Only this Mac changed the key: keep it and write it to the shared file.
        case keepLocal(Any?)
        /// Only the shared file changed the key: apply it locally.
        case useShared(Any?)
        /// The shared side explicitly deleted the key: delete it locally.
        case delete
        /// Both sides changed the key differently: keep both, ask the user.
        /// A nil `shared` means the shared side deleted the key.
        case conflict(local: Any?, shared: Any?)

        static func == (lhs: KeyDecision, rhs: KeyDecision) -> Bool {
            switch (lhs, rhs) {
            case (.agree, .agree), (.agreeAbsent, .agreeAbsent), (.delete, .delete):
                return true
            case let (.keepLocal(a), .keepLocal(b)), let (.useShared(a), .useShared(b)):
                return a as? NSObject == b as? NSObject
            case let (.conflict(al, as_), .conflict(bl, bs)):
                return al as? NSObject == bl as? NSObject && as_ as? NSObject == bs as? NSObject
            default:
                return false
            }
        }
    }

    /// Compare one key across baseline, local and incoming values.
    ///
    /// The baseline is the last common agreed value. `sharedDeleted` marks a key
    /// the incoming envelope explicitly deleted (a tombstone). A key absent from
    /// the incoming file without a tombstone is treated as unchanged from the
    /// baseline, so an older writer that never carried the key cannot clear it.
    static func decision(for key: String,
                         baseline: Any?,
                         local: Any?,
                         incoming: Any?,
                         baselineHadKey: Bool,
                         sharedHadKey: Bool,
                         sharedDeleted: Bool = false) -> KeyDecision {
        if sharedDeleted {
            guard baselineHadKey else {
                // The tombstone names a key this Mac never agreed on. If the
                // key has a local value, that value is a local-only change to
                // publish; otherwise there is nothing to do.
                if let local { return .keepLocal(local) }
                return .agreeAbsent
            }
            // Both sides deleting the same key is agreement, not a conflict.
            if local == nil {
                return .agreeAbsent
            }
            if same(local, baseline, key: key) {
                return .delete
            }
            // Local changed the key the shared side deleted: a real conflict.
            return .conflict(local: local, shared: nil)
        }

        let effectiveIncoming: Any? = sharedHadKey ? incoming : baseline
        let localChanged = !same(local, baseline, key: key)
        let sharedChanged = !same(effectiveIncoming, baseline, key: key)

        switch (localChanged, sharedChanged) {
        case (false, false):
            return effectiveIncoming == nil ? .agreeAbsent : .agree
        case (true, false):
            return .keepLocal(local)
        case (false, true):
            return .useShared(effectiveIncoming)
        case (true, true):
            if same(local, effectiveIncoming, key: key) {
                return effectiveIncoming == nil ? .agreeAbsent : .agree
            }
            return .conflict(local: local, shared: effectiveIncoming)
        }
    }

    /// The baseline to keep after reconciling when some keys conflict: the
    /// incoming shared state, but with the pre-conflict baseline restored for
    /// the conflicting keys. Advancing those keys to the incoming value would
    /// make the local value look like a one-sided edit on the next pass (or
    /// after a relaunch) and publish it without the user's choice.
    static func baselineHoldingConflicts(incoming: [String: Any],
                                         mergeBase: [String: Any],
                                         conflictKeys: Set<String>) -> [String: Any] {
        var held = incoming
        for key in conflictKeys {
            if let base = mergeBase[key] {
                held[key] = base
            } else {
                held.removeValue(forKey: key)
            }
        }
        return held
    }

    /// Tombstones to carry into a merged write: incoming tombstones plus newly
    /// deleted keys, minus any key that is present again. Dropping an incoming
    /// tombstone would let an offline Mac treat the deleted key as merely
    /// omitted and keep its old value.
    static func carriedDeletions(incoming: Set<String>,
                                 newlyDeleted: Set<String>,
                                 presentKeys: Set<String>) -> Set<String> {
        incoming.union(newlyDeleted).subtracting(presentKeys)
    }

    /// Whether two optional values represent the same setting. Two nils match;
    /// a nil and a value never do.
    static func same(_ lhs: Any?, _ rhs: Any?, key: String) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (l?, r?):
            return matchesPortableValue(l, r, key: key)
        default:
            return false
        }
    }

    /// Whether two portable values represent the same setting. JSON re-encoding
    /// can change object key order without a real change, so compare decoded
    /// objects for the JSON-typed keys.
    static func matchesPortableValue(_ lhs: Any, _ rhs: Any, key: String) -> Bool {
        if lhs as? NSObject == rhs as? NSObject { return true }
        switch key {
        case DefaultsKey.textSnippets:
            guard let l = lhs as? Data, let r = rhs as? Data else { return false }
            return (try? JSONDecoder().decode([TextSnippet].self, from: l)) ==
                   (try? JSONDecoder().decode([TextSnippet].self, from: r))
        default:
            return false
        }
    }
}
