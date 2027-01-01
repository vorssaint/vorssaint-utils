// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Access to the one folder that holds the "Allow in the Menu Bar" switches.
/// The user picks it in an open panel, so Full Disk Access is never involved.
/// The folder is granted rather than the file: cfprefsd replaces the plist on
/// every change, which would leave a bookmark to the file itself stale.
enum MenuBarAppAccess {
    private static let group = "group.com.apple.controlcenter"
    private static var key: String { DefaultsKey.menuBarHiderVisibilityBookmark }

    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/\(group)/Library/Preferences", isDirectory: true)
    }

    static var isGranted: Bool { UserDefaults.standard.data(forKey: key) != nil }

    static func forget() { UserDefaults.standard.removeObject(forKey: key) }

    @MainActor
    static func request(message: String, prompt: String) -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        panel.message = message
        panel.prompt = prompt
        guard panel.runModal() == .OK, let chosen = panel.url, isFolder(chosen),
              let bookmark = try? chosen.bookmarkData(options: .withSecurityScope,
                                                      includingResourceValuesForKeys: nil, relativeTo: nil)
        else { return false }
        UserDefaults.standard.set(bookmark, forKey: key)
        return true
    }

    private static func isFolder(_ url: URL) -> Bool {
        url.standardizedFileURL.path == folder.standardizedFileURL.path
    }

    private static func withFile<T>(_ body: (URL) throws -> T) throws -> T {
        var stale = false
        guard let bookmark = UserDefaults.standard.data(forKey: key),
              let granted = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withSecurityScope],
                                     relativeTo: nil, bookmarkDataIsStale: &stale),
              isFolder(granted) else { throw CocoaError(.fileReadNoPermission) }
        let started = granted.startAccessingSecurityScopedResource()
        defer { if started { granted.stopAccessingSecurityScopedResource() } }
        let file = folder.appendingPathComponent(group + ".plist")
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              file.resolvingSymlinksInPath().path == file.path else { throw CocoaError(.fileReadNoPermission) }
        return try body(file)
    }

    static func read() throws -> Data { try withFile { try Data(contentsOf: $0) } }

    /// Changes a single key through cfprefsd, which tells MenuBarAgent about it.
    /// Replacing the file would drop concurrent edits to unrelated settings and
    /// would not be noticed until MenuBarAgent restarts.
    static func write(_ applications: Data) throws {
        try withFile { file in
            let domain = file.deletingPathExtension().path as CFString
            CFPreferencesSetValue("trackedApplications" as CFString, applications as CFData, domain,
                                  kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            else { throw MenuBarAppList.Failure.unavailable }
        }
    }
}
