// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Strings for settings sync on the Advanced page. Same contract as the other
/// FeatureStrings structs: a flat struct with one static per language. English
/// is complete; the other languages fall back to English until translated, so
/// adding a field here does not require a translated line in all 18 languages
/// to ship (unlike the global Strings catalog).
struct SettingsSyncStrings {
    // Section
    let sectionTitle: String
    let sectionDescription: String

    // Enable + setup
    let enableToggle: String
    let chooseFile: String
    let chooseFileDescription: String
    let changeFile: String
    let createFile: String
    let noFileChosen: String

    // Categories
    let categoriesTitle: String
    let categoryDescription: String
    let categoryShortcuts: String
    let categoryWindowLayout: String
    let categoryAppearance: String
    let categorySnippets: String
    let snippetsWarning: String

    // First connection
    let firstConnectionTitle: String
    let firstConnectionBody: String
    let useShared: String
    let publishThisMac: String
    let publishAction: String

    // Status
    let statusDisabled: String
    let statusReadyToPublish: String
    let statusChooseUseOrPublish: String
    let statusSyncing: String
    let statusPendingConflict: String
    let statusError: String

    // Conflicts
    let conflictTitle: String
    let conflictBody: String
    let keepThisMac: String
    let useSharedVersion: String
    let keyUnknown: String

    // Errors
    let errorUnreadable: String
    let errorFuture: String

    // Snapshot
    let restoreSnapshot: String
    let snapshotRestored: String
    let noSnapshot: String
}

extension SettingsSyncStrings {
    static var current: SettingsSyncStrings { .enUS }

    static func localized(_ language: AppLanguage) -> SettingsSyncStrings {
        // Only English is written; other languages fall back until translated.
        switch language {
        case .enUS: return .enUS
        default: return .enUS
        }
    }

    static let enUS = SettingsSyncStrings(
        sectionTitle: "Sync selected settings",
        sectionDescription: "Keep chosen preferences the same across your Macs using a file in a folder you already sync (iCloud Drive, Dropbox, Syncthing, git). This Mac opts in separately. The app provides no sync service or account, and works offline. The file is readable and may be uploaded by your sync provider, so don't include anything you would not store there.",
        enableToggle: "Sync settings with a shared file",
        chooseFile: "Choose Sync File…",
        chooseFileDescription: "Pick a file in a folder shared between your Macs, or create a new one. On another Mac, choose the same file to join.",
        changeFile: "Change File…",
        createFile: "Create Sync File…",
        noFileChosen: "No sync file chosen",
        categoriesTitle: "What to sync",
        categoryDescription: "Only the categories you select are written to the shared file. Everything else, including machine-specific state and permissions, stays on this Mac.",
        categoryShortcuts: "Keyboard shortcuts",
        categoryWindowLayout: "Window layout preferences",
        categoryAppearance: "App appearance",
        categorySnippets: "Text snippets",
        snippetsWarning: "Text snippets contain personal content you have written. They will be stored in the shared file in readable form. Only enable this if you are comfortable with that.",
        firstConnectionTitle: "This file already has settings",
        firstConnectionBody: "The selected file was written by another Mac. Choose whether to use its settings here, or to publish this Mac's settings over it. A snapshot of this Mac's settings is saved first either way.",
        useShared: "Use Shared Settings",
        publishThisMac: "Publish This Mac's Settings",
        publishAction: "Publish",
        statusDisabled: "Sync is off.",
        statusReadyToPublish: "Ready to publish this Mac's settings to the shared file.",
        statusChooseUseOrPublish: "Choose whether to use the shared settings or publish this Mac's.",
        statusSyncing: "Syncing.",
        statusPendingConflict: "A setting changed on both Macs. Choose which version to keep.",
        statusError: "Sync problem",
        conflictTitle: "A setting changed on both Macs",
        conflictBody: "Both this Mac and the shared file changed the same setting since they last agreed. Keep this Mac's version, or use the shared version.",
        keepThisMac: "Keep This Mac's Version",
        useSharedVersion: "Use Shared Version",
        keyUnknown: "Setting",
        errorUnreadable: "The sync file could not be read. Local settings are unchanged.",
        errorFuture: "The sync file was written by a newer Vorssaint version. Local settings are unchanged.",
        restoreSnapshot: "Restore Pre-Sync Snapshot",
        snapshotRestored: "Restored this Mac's pre-sync settings.",
        noSnapshot: "No pre-sync snapshot was saved."
    )
}
