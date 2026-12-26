// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Finder Sync supplies the folder menu. The path bar only exposes Services.
final class FinderWindowService: NSObject {
    static let shared = FinderWindowService()

    @objc func openFinderWindow(_ input: NSPasteboard, userData: String?,
                                error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard FinderNewFileService.windowEnabled, input.pasteboardItems?.count == 1 else {
            NSSound.beep()
            return
        }
        var items = input.readObjects(forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if items.isEmpty, let paths = input.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String],
           paths.count == 1, paths[0].hasPrefix("/") {
            items = paths.map { URL(fileURLWithPath: $0) }
        }
        Self.open(items, allowFile: true)
    }

    static func open(_ items: [URL], allowFile: Bool) {
        guard FinderNewFileService.windowEnabled,
              let folder = FinderNewFileRequest.windowFolder(for: items, allowFile: allowFile) else {
            NSSound.beep()
            return
        }
        let result = AppleScriptRunner.run("""
            set destinationFolder to (POSIX file \(AppleScriptRunner.literal(folder.path))) as alias
            tell application "Finder"
                set createdWindow to make new Finder window to destinationFolder
                activate
            end tell
            """)
        if !result.ok {
            let alert = NSAlert()
            alert.messageText = FeatureStrings.finderNewFile(L10n.shared.language).openWindow
            alert.informativeText = result.output
            alert.runModal()
        }
    }
}
