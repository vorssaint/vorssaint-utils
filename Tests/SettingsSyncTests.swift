// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Settings sync pure logic: envelope validation, the category allowlist, and
/// the three-way baseline/local/incoming comparison (including explicit
/// deletions and same-key conflicts).
enum SettingsSyncTests {
    static func run(_ suite: TestSuite) {
        envelopeRoundTrips(suite)
        allowlistIsSafe(suite)
        deletionsAreUnambiguous(suite)
        threeWayDecisions(suite)
        rejectsBadFiles(suite)
        snippetsCompareByContent(suite)
        conflictAndTombstoneHelpers(suite)
    }

    private static func envelopeRoundTrips(_ suite: TestSuite) {
        let payload = SettingsSyncSupport.envelope(
            appVersion: "9.9.9",
            writer: "com.vorssaint.utils#abc",
            revision: 7,
            baseRevision: 5,
            categories: [.shortcuts, .appearance],
            deletions: [DefaultsKey.hotkeyEnabled],
            settings: [
                DefaultsKey.keepAwakeShortcut: "control+option+command:40",
                DefaultsKey.appearance: "dark",
            ])
        suite.expect(SettingsSyncSupport.formatVersion(from: payload) == SettingsSyncSupport.envelopeVersion,
                     "the envelope records the current schema version")
        suite.expect(SettingsSyncSupport.revision(from: payload) == 7, "the envelope records its revision")
        suite.expect(SettingsSyncSupport.baseRevision(from: payload) == 5, "the envelope records its base revision")
        suite.expect(SettingsSyncSupport.writer(from: payload) == "com.vorssaint.utils#abc",
                     "the envelope records its writer")
        suite.expect(Set(SettingsSyncSupport.categories(from: payload) ?? []) == [.shortcuts, .appearance],
                     "the envelope records its categories")
        suite.expect(SettingsSyncSupport.deletions(from: payload) == [DefaultsKey.hotkeyEnabled],
                     "the envelope records explicit deletions")
        let settings = SettingsSyncSupport.sanitizedEnvelope(from: payload) ?? [:]
        suite.expect(settings[DefaultsKey.keepAwakeShortcut] as? String == "control+option+command:40",
                     "sanitizing keeps a valid shortcut")
        suite.expect(settings[DefaultsKey.appearance] as? String == "dark", "sanitizing keeps a valid appearance")
        suite.expect(settings.count == 2, "sanitizing keeps exactly the two supplied keys")
    }

    private static func allowlistIsSafe(_ suite: TestSuite) {
        let portable = SettingsSyncSupport.portableKeys
        suite.expect(!portable.isEmpty, "the allowlist is not empty")
        suite.expect(portable.isDisjoint(with: SettingsSyncSupport.neverSyncedKeys),
                     "no reviewed-never-synced key is reachable through a category")
        suite.expect(portable.isDisjoint(with: SettingsBackupSupport.machineStateKeys),
                     "no machine-state key is reachable through a category")
        let exportable = SettingsBackupSupport.exportKeys()
        suite.expect(portable.isSubset(of: exportable),
                     "every synced key is also a portable backup key")
        suite.expect(SettingsSyncSupport.keys(for: .snippets) == [DefaultsKey.textSnippets],
                     "snippets are their own category with a single key")
        for category in SettingsSyncSupport.SyncCategory.allCases {
            suite.expect(!SettingsSyncSupport.keys(for: category).isEmpty,
                         "category \(category.rawValue) carries at least one key")
        }
        let union = SettingsSyncSupport.keys(for: Set(SettingsSyncSupport.SyncCategory.allCases))
        suite.expect(union == portable, "the union of categories equals the portable set")
        let categorySets = SettingsSyncSupport.SyncCategory.allCases.map {
            SettingsSyncSupport.keys(for: $0)
        }
        for i in categorySets.indices {
            for j in categorySets.indices where j > i {
                suite.expect(categorySets[i].isDisjoint(with: categorySets[j]),
                             "categories do not share keys")
            }
        }
        suite.expect(!SettingsSyncSupport.keys(for: .windowLayout).contains(DefaultsKey.appearance),
                     "app appearance is only in the appearance category")
    }

    private static func deletionsAreUnambiguous(_ suite: TestSuite) {
        // Absence without a tombstone must not clear a key the baseline held.
        let omitted = SettingsSyncSupport.decision(
            for: DefaultsKey.appearance, baseline: "dark", local: "dark", incoming: nil,
            baselineHadKey: true, sharedHadKey: false, sharedDeleted: false)
        if case .agree = omitted {} else {
            suite.expect(false, "an omitted key is treated as unchanged, not deleted")
        }

        // An explicit tombstone deletes a key that was unchanged locally.
        let deleted = SettingsSyncSupport.decision(
            for: DefaultsKey.appearance, baseline: "dark", local: "dark", incoming: nil,
            baselineHadKey: true, sharedHadKey: false, sharedDeleted: true)
        if case .delete = deleted {} else {
            suite.expect(false, "a tombstone deletes an unchanged key")
        }

        // Both sides deleting the same key agree; it is not a nil-vs-nil conflict.
        let bothDeleted = SettingsSyncSupport.decision(
            for: DefaultsKey.appearance, baseline: "dark", local: nil, incoming: nil,
            baselineHadKey: true, sharedHadKey: false, sharedDeleted: true)
        if case .agreeAbsent = bothDeleted {} else {
            suite.expect(false, "matching deletions agree instead of conflicting")
        }

        // A tombstone for a key the baseline never held is a no-op.
        let pointless = SettingsSyncSupport.decision(
            for: DefaultsKey.appearance, baseline: nil, local: nil, incoming: nil,
            baselineHadKey: false, sharedHadKey: false, sharedDeleted: true)
        if case .agreeAbsent = pointless {} else {
            suite.expect(false, "a tombstone for an absent key is ignored")
        }

        // A tombstone for a baseline-absent key that this Mac does have locally
        // must not be swallowed: the local value is a change to publish.
        let localOnly = SettingsSyncSupport.decision(
            for: DefaultsKey.appearance, baseline: nil, local: "light", incoming: nil,
            baselineHadKey: false, sharedHadKey: false, sharedDeleted: true)
        if case let .keepLocal(value) = localOnly {
            suite.expect(value as? String == "light",
                         "a local value survives a tombstone with no baseline to delete")
        } else {
            suite.expect(false, "a tombstone with no baseline keeps a present local value")
        }

        // A tombstone against a locally edited key is a conflict, both kept.
        let conflict = SettingsSyncSupport.decision(
            for: DefaultsKey.appearance, baseline: "dark", local: "light", incoming: nil,
            baselineHadKey: true, sharedHadKey: false, sharedDeleted: true)
        if case let .conflict(local, shared) = conflict {
            suite.expect(local as? String == "light", "the conflict keeps this Mac's edited value")
            suite.expect(shared == nil, "the conflict records the shared side as a deletion")
        } else {
            suite.expect(false, "a deletion against a local edit is a conflict")
        }
    }

    private static func threeWayDecisions(_ suite: TestSuite) {
        func decide(_ base: Any?, _ local: Any?, _ incoming: Any?) -> SettingsSyncSupport.KeyDecision {
            SettingsSyncSupport.decision(
                for: DefaultsKey.appearance, baseline: base, local: local, incoming: incoming,
                baselineHadKey: base != nil, sharedHadKey: incoming != nil)
        }

        if case .agree = decide("dark", "dark", "dark") {} else {
            suite.expect(false, "unchanged on both sides agrees")
        }
        if case let .keepLocal(value) = decide("dark", "light", "dark") {
            suite.expect(value as? String == "light", "a local-only change is kept")
        } else {
            suite.expect(false, "a local-only change is keepLocal")
        }
        if case let .useShared(value) = decide("dark", "dark", "light") {
            suite.expect(value as? String == "light", "a shared-only change is applied")
        } else {
            suite.expect(false, "a shared-only change is useShared")
        }
        if case .agree = decide("dark", "light", "light") {} else {
            suite.expect(false, "both sides reaching the same value agrees")
        }
        if case let .conflict(local, shared) = decide("dark", "light", "auto") {
            suite.expect(local as? String == "light" && shared as? String == "auto",
                         "different edits on both sides keep both values")
        } else {
            suite.expect(false, "different edits on both sides conflict")
        }
        if case .agreeAbsent = decide(nil, nil, nil) {} else {
            suite.expect(false, "a key absent everywhere agrees as absent")
        }
    }

    private static func rejectsBadFiles(_ suite: TestSuite) {
        let future: [String: Any] = [
            SettingsSyncSupport.formatVersionKey: SettingsSyncSupport.envelopeVersion + 1,
            SettingsSyncSupport.settingsKey: [String: Any](),
        ]
        suite.expect(SettingsSyncSupport.isFutureVersion(future),
                     "a newer schema version is recognised as future")
        suite.expect(SettingsSyncSupport.sanitizedEnvelope(from: future) == nil,
                     "a newer schema version is not read")
        suite.expect(SettingsSyncSupport.sanitizedEnvelope(from: [SettingsSyncSupport.settingsKey: [String: Any]()]) == nil,
                     "a payload without a version is rejected")

        // A backup file (different format key) is not a sync file.
        let backup: [String: Any] = [
            SettingsBackupSupport.formatVersionKey: 1,
            SettingsBackupSupport.settingsKey: [DefaultsKey.appearance: "dark"],
        ]
        suite.expect(SettingsSyncSupport.sanitizedEnvelope(from: backup) == nil,
                     "a backup file is not mistaken for a sync file")

        // Wrong-shaped values are dropped, keys outside the allowlist too.
        let tampered = SettingsSyncSupport.envelope(
            appVersion: "1", revision: 1, baseRevision: 0, categories: [.appearance],
            settings: [DefaultsKey.hotkeyEnabled: "not a bool",
                       DefaultsKey.commandBarFileScopes: Data(),
                       DefaultsKey.appearance: "light"])
        let cleaned = SettingsSyncSupport.sanitizedEnvelope(from: tampered) ?? [:]
        suite.expect(cleaned[DefaultsKey.hotkeyEnabled] == nil, "a wrongly typed value is dropped")
        suite.expect(cleaned[DefaultsKey.commandBarFileScopes] == nil, "a non-allowlisted key is dropped")
        suite.expect(cleaned[DefaultsKey.appearance] as? String == "light", "a valid value survives")

        // Allowlisted keys with no registered default are validated explicitly.
        let snippets = Data(#"[{"id":"00000000-0000-0000-0000-000000000001","name":"Hi","trigger":";h","replacement":"Hello","expansion":"immediate","enabled":true,"ignoresCase":false,"folder":"","showsInLibrary":true}]"#.utf8)
        suite.expect(SettingsSyncSupport.valueLooksRight(DefaultsKey.textSnippets, snippets),
                     "a well-formed snippet payload is accepted")
        suite.expect(!SettingsSyncSupport.valueLooksRight(DefaultsKey.textSnippets, "not data"),
                     "a string where snippet data belongs is rejected")
        suite.expect(!SettingsSyncSupport.valueLooksRight(DefaultsKey.textSnippets, Data("not json".utf8)),
                     "malformed snippet data is rejected")
        suite.expect(!SettingsSyncSupport.valueLooksRight(DefaultsKey.menuBarCPU, 1),
                     "a non-Boolean menu bar metric is rejected")
        suite.expect(SettingsSyncSupport.valueLooksRight(DefaultsKey.systemShortcutTakeOverKeys, ["f1"]),
                     "a string list for the shortcut takeover key is accepted")
        let snippetEnvelope = SettingsSyncSupport.envelope(
            appVersion: "1", revision: 1, baseRevision: 0, categories: [.snippets],
            settings: [DefaultsKey.textSnippets: "not data"])
        suite.expect(SettingsSyncSupport.sanitizedEnvelope(from: snippetEnvelope)?[DefaultsKey.textSnippets] == nil,
                     "a wrong-typed snippet payload never survives sanitizing")

        // Revisions that cannot be incremented are rejected instead of trapping
        // on the next local change.
        let huge = SettingsSyncSupport.envelope(
            appVersion: "1", revision: Int.max, baseRevision: 0,
            categories: [.appearance], settings: [DefaultsKey.appearance: "light"])
        suite.expect(!SettingsSyncSupport.revisionIsUsable(huge),
                     "a revision at Int.max is not usable")
        suite.expect(SettingsSyncSupport.sanitizedEnvelope(from: huge) == nil,
                     "a sync file with an increment-unusable revision is rejected")
        let top = SettingsSyncSupport.envelope(
            appVersion: "1", revision: SettingsSyncSupport.maximumRevision, baseRevision: 0,
            categories: [.appearance], settings: [DefaultsKey.appearance: "light"])
        suite.expect(SettingsSyncSupport.revisionIsUsable(top),
                     "the largest incrementable revision is accepted")
        let beyond = SettingsSyncSupport.envelope(
            appVersion: "1", revision: SettingsSyncSupport.maximumRevision + 1, baseRevision: 0,
            categories: [.appearance], settings: [DefaultsKey.appearance: "light"])
        suite.expect(!SettingsSyncSupport.revisionIsUsable(beyond),
                     "a revision one past the terminal value is rejected")
        let negative = SettingsSyncSupport.envelope(
            appVersion: "1", revision: -1, baseRevision: 0,
            categories: [.appearance], settings: [DefaultsKey.appearance: "light"])
        suite.expect(!SettingsSyncSupport.revisionIsUsable(negative),
                     "a negative revision is rejected")
    }

    private static func snippetsCompareByContent(_ suite: TestSuite) {
        let a = Data(#"[{"id":"00000000-0000-0000-0000-000000000001","name":"Hi","trigger":";h","replacement":"Hello","expansion":"immediate","enabled":true,"ignoresCase":false,"folder":"","showsInLibrary":true}]"#.utf8)
        let b = Data(#"[{"showsInLibrary":true,"folder":"","ignoresCase":false,"enabled":true,"expansion":"immediate","replacement":"Hello","trigger":";h","name":"Hi","id":"00000000-0000-0000-0000-000000000001"}]"#.utf8)
        suite.expect(SettingsSyncSupport.matchesPortableValue(a, b, key: DefaultsKey.textSnippets),
                     "snippets compare by decoded content, not key order")
        suite.expect(!SettingsSyncSupport.matchesPortableValue(a, Data(#"[]"#.utf8), key: DefaultsKey.textSnippets),
                     "different snippet lists do not match")
        suite.expect(SettingsSyncSupport.same(nil, nil, key: DefaultsKey.textSnippets),
                     "two absent snippet lists match")
    }

    private static func conflictAndTombstoneHelpers(_ suite: TestSuite) {
        let base: [String: Any] = [DefaultsKey.appearance: "light",
                                    DefaultsKey.hotkeyEnabled: true]
        let incoming: [String: Any] = [DefaultsKey.appearance: "dark",
                                       DefaultsKey.hotkeyEnabled: true]
        let held = SettingsSyncSupport.baselineHoldingConflicts(
            incoming: incoming, mergeBase: base, conflictKeys: [DefaultsKey.appearance])
        suite.expect(held[DefaultsKey.appearance] as? String == "light",
                     "a conflicted key keeps its pre-conflict baseline")
        suite.expect(held[DefaultsKey.hotkeyEnabled] as? Bool == true,
                     "non-conflicting keys take the incoming value")

        // Re-evaluating against the held baseline must still be a conflict, not
        // a one-sided local edit that would auto-publish.
        let redecision = SettingsSyncSupport.decision(
            for: DefaultsKey.appearance, baseline: held[DefaultsKey.appearance],
            local: "auto", incoming: "dark",
            baselineHadKey: true, sharedHadKey: true)
        if case .conflict = redecision {
        } else {
            suite.expect(false, "a held conflict stays a conflict until it is resolved")
        }

        let incomingDeletions: Set<String> = [DefaultsKey.dockPreviewOpenDelay]
        let carried = SettingsSyncSupport.carriedDeletions(
            incoming: incomingDeletions,
            newlyDeleted: [DefaultsKey.hotkeyEnabled],
            presentKeys: [DefaultsKey.hotkeyEnabled, DefaultsKey.appearance])
        suite.expect(carried.contains(DefaultsKey.dockPreviewOpenDelay),
                     "an incoming tombstone is carried into a merged write")
        suite.expect(!carried.contains(DefaultsKey.hotkeyEnabled),
                     "a key present again is not left tombstoned")
    }
}
