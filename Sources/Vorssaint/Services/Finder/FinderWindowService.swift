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
        let commands = placement(for: folder)
        let result = AppleScriptRunner.run("""
            set destinationFolder to (POSIX file \(AppleScriptRunner.literal(folder.path))) as alias
            tell application "Finder"
                \(commands.before)
                set createdWindow to make new Finder window to destinationFolder
                \(commands.after)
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

    /// Both entry points lack a source window ID. Only use a matching, frontmost
    /// Finder window and recheck its identity and bounds before changing anything.
    private static func placement(for folder: URL) -> (before: String, after: String) {
        let none = ("", "")
        guard UserDefaults.standard.bool(forKey: DefaultsKey.finderPlaceWindows),
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder",
              let top = NSScreen.screens.first?.frame.maxY else { return none }
        let snapshot = AppleScriptRunner.run("""
            tell application "Finder"
                set w to front Finder window
                if collapsed of w then return ""
                set sourcePath to POSIX path of (target of w as alias)
                set AppleScript's text item delimiters to ","
                return (({id of w} & (bounds of w)) as text) & "," & sourcePath
            end tell
            """)
        let fields = snapshot.output.split(separator: ",", maxSplits: 5, omittingEmptySubsequences: false)
        guard snapshot.ok, fields.count == 6, fields[5].hasPrefix("/"),
              FinderWindowPlacement.matchesSource(URL(fileURLWithPath: String(fields[5])), destination: folder),
              let id = Int(fields[0]), let x = Int(fields[1]), let y = Int(fields[2]),
              let endX = Int(fields[3]), let endY = Int(fields[4]), endX > x, endY > y else { return none }
        let source = CGRect(x: x, y: y, width: endX - x, height: endY - y)
        // Finder uses a top-left origin, AppKit uses a bottom-left origin.
        let screens = NSScreen.screens.map { screen -> CGRect in
            let r = screen.visibleFrame
            return CGRect(x: r.minX, y: top - r.maxY, width: r.width, height: r.height).integral
        }
        let split = UserDefaults.standard.bool(forKey: DefaultsKey.finderSplitWindows)
        guard let work = FinderWindowPlacement.workArea(for: source, screens: screens),
              let pair = FinderWindowPlacement.layout(source: source, work: work, split: split) else { return none }
        func bounds(_ r: CGRect) -> String {
            "{\(Int(r.minX)), \(Int(r.minY)), \(Int(r.maxX)), \(Int(r.maxY))}"
        }
        let before = """
            set canPlace to false
            try
                set originWindow to front Finder window
                set canPlace to (id of originWindow is \(id) and bounds of originWindow is \(bounds(source)))
            end try
            """
        let resize = pair.original == source ? "" : "set bounds of Finder window id \(id) to \(bounds(pair.original))"
        let after = """
            if canPlace then
                try
                    set bounds of createdWindow to \(bounds(pair.new))
                    if bounds of createdWindow is \(bounds(pair.new)) then
                        \(resize)
                    end if
                end try
            end if
            """
        return (before, after)
    }
}
