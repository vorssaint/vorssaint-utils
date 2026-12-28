// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

/// Security-scoped access to the two macOS-owned locations the protection
/// indicator option edits: `com.apple.universalaccess.plist` (the Live Activity
/// hidden-clients list) and Control Center's group-container Preferences folder
/// (the fallback menu-bar icon's allowlist).
///
/// macOS refuses in-process writes to those locations without access, and the
/// private API can report success anyway. Choosing the file (or folder) once in
/// an Open panel gives Vorssaint access to just that location and macOS records
/// the grant, which the stored security-scoped bookmark reapplies on later
/// launches.
enum ProtectionIndicatorFileAccess {
    private static let universalAccessBookmarkKey = "vorss.protectionIndicator.universalAccessBookmark"
    private static let controlCenterBookmarkKey = "vorss.protectionIndicator.controlCenterBookmark"
    private static var universalActive = false
    private static var controlCenterActive = false

    /// ~/Library/Preferences/com.apple.universalaccess.plist
    static var universalAccessURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.universalaccess.plist")
    }

    /// ~/Library/Group Containers/group.com.apple.controlcenter/Library/Preferences
    static var controlCenterPrefsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(
                "Library/Group Containers/group.com.apple.controlcenter/Library/Preferences",
                isDirectory: true)
    }

    /// The Control Center store inside that folder.
    static var controlCenterPlistURL: URL {
        controlCenterPrefsURL.appendingPathComponent("group.com.apple.controlcenter.plist")
    }

    // MARK: - Bookmarks

    private static func loadBookmark(for key: String, refreshIfStale: Bool) -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data,
                                 options: .withSecurityScope,
                                 bookmarkDataIsStale: &stale) else { return nil }
        if stale {
            UserDefaults.standard.removeObject(forKey: key)
            if refreshIfStale,
               let fresh = try? url.bookmarkData(options: .withSecurityScope,
                                                 includingResourceValuesForKeys: nil,
                                                 relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: key)
            }
        }
        return url
    }

    /// Starts accessing the stored security-scoped bookmark for the Live
    /// Activity preferences file. False when there is no bookmark or it is stale.
    @discardableResult
    static func startAccessingUniversalAccess() -> Bool {
        if universalActive { return true }
        guard let url = loadBookmark(for: universalAccessBookmarkKey, refreshIfStale: false),
              url.standardizedFileURL == universalAccessURL.standardizedFileURL else { return false }
        _ = url.startAccessingSecurityScopedResource()
        universalActive = true
        return true
    }

    /// Starts accessing the stored security-scoped bookmark for Control Center's
    /// Preferences folder.
    @discardableResult
    static func startAccessingControlCenter() -> Bool {
        if controlCenterActive { return true }
        guard let url = loadBookmark(for: controlCenterBookmarkKey, refreshIfStale: false),
              url.standardizedFileURL == controlCenterPrefsURL.standardizedFileURL else { return false }
        _ = url.startAccessingSecurityScopedResource()
        controlCenterActive = true
        return true
    }

    // MARK: - Asking for access

    /// Shows the Open panel that grants access to `com.apple.universalaccess.plist`.
    /// Returns true when the person picked the file and the bookmark was stored.
    @MainActor
    @discardableResult
    static func requestUniversalAccess() -> Bool {
        NSApp.activate()
        let target = universalAccessURL.standardizedFileURL
        let panel = NSOpenPanel()
        panel.directoryURL = target.deletingLastPathComponent()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = true
        panel.prompt = "Allow"
        panel.title = "Allow Access to Live Activity Settings"
        panel.message = "Select “com.apple.universalaccess.plist”, then click Allow. "
            + "Vorssaint changes only the Live Activity entry in that file."
        guard panel.runModal() == .OK,
              let picked = panel.url?.standardizedFileURL,
              picked.path == target.path else { return false }

        // macOS records the grant itself; the bookmark reapplies it at launch.
        if let bookmark = try? picked.bookmarkData(options: .withSecurityScope,
                                                  includingResourceValuesForKeys: nil,
                                                  relativeTo: nil) {
            UserDefaults.standard.set(bookmark, forKey: universalAccessBookmarkKey)
        }
        _ = picked.startAccessingSecurityScopedResource()
        universalActive = true
        return universalActive
    }

    /// Shows the Open panel that grants access to Control Center's Preferences
    /// folder, handling the macOS "data from other apps" prompt on the way.
    @MainActor
    @discardableResult
    static func requestControlCenterAccess() -> Bool {
        NSApp.activate()
        let target = controlCenterPrefsURL.standardizedFileURL
        // Touching the container first brings up macOS's "data from other apps" prompt.
        let fd = open(target.path, O_RDONLY)
        if fd >= 0 { close(fd) }

        let panel = NSOpenPanel()
        panel.directoryURL = target
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = true
        panel.prompt = "Allow"
        panel.title = "Allow Access to Menu Bar Settings"
        panel.message = "Click Allow to choose this “Preferences” folder. "
            + "Vorssaint changes only Control Center's menu bar list."
        guard panel.runModal() == .OK,
              let picked = panel.url?.standardizedFileURL,
              picked.path == target.path else { return false }

        if let bookmark = try? picked.bookmarkData(options: .withSecurityScope,
                                                  includingResourceValuesForKeys: nil,
                                                  relativeTo: nil) {
            UserDefaults.standard.set(bookmark, forKey: controlCenterBookmarkKey)
        }
        _ = picked.startAccessingSecurityScopedResource()
        controlCenterActive = true
        return controlCenterActive
    }

    /// Reapplies saved bookmarks at launch; access stays on until the process exits.
    static func restoreBookmarks() {
        _ = startAccessingUniversalAccess()
        _ = startAccessingControlCenter()
    }

    /// Asks for whichever of the two locations doesn't have access yet.
    /// Returns true when both are granted afterwards.
    @MainActor
    @discardableResult
    static func requestAllNeeded() -> Bool {
        var granted = startAccessingUniversalAccess()
        if !granted { granted = requestUniversalAccess() }
        if granted && !startAccessingControlCenter() {
            granted = requestControlCenterAccess()
        }
        return granted
    }
}
