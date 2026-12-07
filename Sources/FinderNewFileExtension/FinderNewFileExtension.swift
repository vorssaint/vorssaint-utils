// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import FinderSync

@objc(FinderNewFileExtension)
final class FinderNewFileExtension: FIFinderSync {
    private struct Action {
        let id: UUID
        // Finder can omit the toolbar's target in a File Provider folder.
        let directory: URL?
    }

    // Finder serializes menu items. Tags survive; representedObject may not.
    // Never reuse a tag, even when old menu snapshots are discarded.
    private var actions: [Int: Action] = [:]
    private var nextTag = 1

    override init() {
        super.init()
        // Finder manages observation; there is no filesystem crawl.
        FIFinderSyncController.default().directoryURLs = [
            URL(fileURLWithPath: "/", isDirectory: true),
            URL(fileURLWithPath: "/Volumes", isDirectory: true)
        ]
    }

    override var toolbarItemName: String {
        let language = FinderNewFileExchange.snapshot()?.language ?? Bundle.main.preferredLocalizations.first ?? "en-US"
        return FinderNewFileStrings.localized(language).title
    }

    override var toolbarItemToolTip: String { toolbarItemName }

    override var toolbarItemImage: NSImage {
        let image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: toolbarItemName) ?? NSImage()
        image.isTemplate = true
        return image
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let controller = FIFinderSyncController.default()
        guard let snapshot = FinderNewFileExchange.snapshot(), snapshot.enabled, !snapshot.entries.isEmpty else { return nil }
        let directory = Self.destination(for: menuKind, snapshot: snapshot,
                                         target: controller.targetedURL,
                                         selection: controller.selectedItemURLs)
        if menuKind != .toolbarItemMenu {
            guard let directory, FinderNewFileRequest.isLocalDirectoryURL(directory) else { return nil }
        }
        let strings = FinderNewFileStrings.localized(snapshot.language)
        // Finder owns this menu and follows the Mac's appearance, not the
        // app's own light/dark preference. Finder also re-encodes extension
        // menu images and drops the template flag, so resolve the menu's
        // appearance once and bake that tone into every image.
        let dark = NSApplication.shared.effectiveAppearance
            .bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if actions.count > 256 { actions.removeAll() }
        let submenu = NSMenu()
        for entry in snapshot.entries {
            guard nextTag < Int.max else { break }
            let item = NSMenuItem(title: entry.title, action: #selector(create(_:)), keyEquivalent: "")
            item.image = Self.menuImage(entry.symbol, dark: dark)
            item.target = self
            item.tag = nextTag
            actions[nextTag] = Action(id: entry.id, directory: directory)
            nextTag += 1
            submenu.addItem(item)
        }
        if menuKind == .toolbarItemMenu { return submenu }
        let menu = NSMenu()
        let parent = NSMenuItem(title: strings.title, action: nil, keyEquivalent: "")
        parent.image = Self.menuImage("doc.badge.plus", dark: dark)
        parent.submenu = submenu
        menu.addItem(parent)
        return menu
    }

    /// Finder stops honoring `isTemplate` when it re-encodes extension menu
    /// images, so a plain template symbol would stay black in a dark menu.
    /// Bake the tone into the symbol's palette and clear the template flag.
    static func menuImage(_ name: String, dark: Bool) -> NSImage? {
        let color: NSColor = dark ? .white : .black
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [color]))
        image?.isTemplate = false
        return image
    }

    static func destination(for kind: FIMenuKind, snapshot: FinderNewFileSnapshot,
                            target: () -> URL?, selection: () -> [URL]?) -> URL? {
        // An installed extension still gets menu requests when the feature is off.
        guard snapshot.enabled, !snapshot.entries.isEmpty else { return nil }
        switch kind {
        case .contextualMenuForContainer, .contextualMenuForSidebar:
            return target()
        case .toolbarItemMenu:
            guard let folder = target(), FinderNewFileRequest.isLocalDirectoryURL(folder),
                  let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                  values.isDirectory == true, values.isPackage == false else { return nil }
            return folder
        case .contextualMenuForItems:
            guard let items = selection(), items.count == 1,
                  let item = items.first else { return nil }
            let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values?.isDirectory == true && values?.isPackage != true { return item }
            if values == nil && item.hasDirectoryPath { return item }
            return item.deletingLastPathComponent()
        default:
            return nil
        }
    }

    @objc private func create(_ item: NSMenuItem) {
        guard let action = actions.removeValue(forKey: item.tag) else { return }
        guard let snapshot = FinderNewFileExchange.snapshot(), snapshot.enabled,
              snapshot.entries.contains(where: { $0.id == action.id }) else { return }
        let request: FinderNewFileRequest
        if let directory = action.directory {
            request = FinderNewFileRequest(customID: action.id, directory: directory)
        } else {
            request = FinderNewFileRequest(choosingDirectoryFor: action.id)
        }
        guard request.isValid() else { return }
        guard let url = request.url else { return }

        let appURL = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard appURL.pathExtension == "app" else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: configuration) { _, error in
            if let error { NSLog("Vorssaint Finder action could not open its host: %@", error.localizedDescription) }
        }
    }
}
