// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

enum FinderNewFileToolbarRecovery {
    /// Finder owns its toolbar. Use its own customization palette when
    /// Accessibility is already granted, otherwise leave the Finder open for
    /// the steps shown in settings.
    static func restore(completion: @escaping (Bool) -> Void) {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.finder") else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        let title = FeatureStrings.finderNewFile(L10n.shared.language).title
        workspace.openApplication(at: url, configuration: .init()) { finder, _ in
            guard let finder, AXIsProcessTrusted() else {
                DispatchQueue.main.async {
                    workspace.open(FileManager.default.homeDirectoryForCurrentUser)
                    completion(false)
                }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let restored = FinderNewFileService.extensionEnabled && restore(in: finder, title: title)
                DispatchQueue.main.async { completion(restored) }
            }
        }
    }

    private static func restore(in finder: NSRunningApplication, title: String) -> Bool {
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        // Reopening the Finder normally brings up its browser window. Open a
        // folder if it still has none (for example, just the Desktop is visible).
        if focusedWindow(of: app) == nil {
            DispatchQueue.main.sync { _ = NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser) }
        }
        guard let window = waitFor({ focusedWindow(of: app) }), sheet(in: window) == nil else { return false }
        let kit = Bundle(for: NSToolbar.self)
        let customize = kit.localizedString(forKey: "Customize Toolbar\\U2026", value: "Customize Toolbar…", table: "Toolbar")
        let commands = CommandBarMenus.items(for: finder.processIdentifier).filter { $0.title == customize }
        guard commands.count == 1, finder.isActive, CommandBarMenus.press(commands[0]) else { return false }
        guard let palette = waitFor({ focusedWindow(of: app).flatMap { sheet(in: $0) } }), finder.isActive else { return false }
        let contents = descendants(of: palette)
        let format = kit.localizedString(forKey: "%@ toolbar item", value: "%@ toolbar item", table: "Accessibility")
        let description = String(format: format, title)
        func paletteItem(in contents: [AXUIElement]) -> AXUIElement? {
            let matches = contents.filter { element in
                guard value(element, kAXRoleAttribute) as? String == kAXImageRole else { return false }
                return value(element, kAXDescriptionAttribute) as? String == description
                    || value(element, kAXTitleAttribute) as? String == description
            }
            // Two installations can contribute identically named palette items.
            return matches.count == 1 ? matches.first : nil
        }
        guard let item = paletteItem(in: contents) else { return false }
        if value(item, kAXEnabledAttribute) as? Bool != false {
            let insert = kit.localizedString(forKey: "Insert at beginning of toolbar", value: nil, table: "Accessibility")
            var actions: CFArray?
            guard AXUIElementCopyActionNames(item, &actions) == .success,
                  let action = (actions as? [String])?.first(where: { name in
                      if name == insert { return true }
                      var description: CFString?
                      return AXUIElementCopyActionDescription(item, name as CFString, &description) == .success
                          && description as String? == insert
                  }), finder.isActive, AXUIElementPerformAction(item, action as CFString) == .success else { return false }
            // AppKit disables palette items present in the toolbar and can
            // replace the original accessibility element when inserting one.
            guard waitFor({
                if value(item, kAXEnabledAttribute) as? Bool == false { return item }
                guard let current = paletteItem(in: descendants(of: palette)),
                      value(current, kAXEnabledAttribute) as? Bool == false else { return nil }
                return current
            }) != nil else { return false }
        }
        let done = kit.localizedString(forKey: "Done", value: nil, table: "Toolbar")
        if let button = contents.first(where: {
            value($0, kAXRoleAttribute) as? String == kAXButtonRole && value($0, kAXTitleAttribute) as? String == done
        }), finder.isActive {
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
        return true
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(element, 0.25)
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    private static func focusedWindow(of app: AXUIElement) -> AXUIElement? {
        guard let window = value(app, kAXFocusedWindowAttribute), CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return (window as! AXUIElement)
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func sheet(in window: AXUIElement) -> AXUIElement? {
        if value(window, kAXRoleAttribute) as? String == kAXSheetRole { return window }
        return children(of: window).first { value($0, kAXRoleAttribute) as? String == kAXSheetRole }
    }

    private static func descendants(of sheet: AXUIElement) -> [AXUIElement] {
        var elements = children(of: sheet)
        var index = 0
        while index < elements.count {
            guard elements.count < 256 else { return [] }
            elements += children(of: elements[index])
            index += 1
        }
        return elements
    }

    /// Window activation and the customization sheet finish asynchronously in Finder.
    private static func waitFor(_ read: () -> AXUIElement?) -> AXUIElement? {
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        repeat {
            if let element = read() { return element }
            Thread.sleep(forTimeInterval: 0.08)
        } while ProcessInfo.processInfo.systemUptime < deadline
        return nil
    }
}
