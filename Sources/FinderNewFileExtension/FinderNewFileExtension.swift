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
    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?

    override init() {
        super.init()
        // Finder manages observation; there is no filesystem crawl.
        refreshObservedDirectories()
        let center = NSWorkspace.shared.notificationCenter
        mountObserver = center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshObservedDirectories()
        }
        unmountObserver = center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshObservedDirectories()
        }
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        if let mountObserver { center.removeObserver(mountObserver) }
        if let unmountObserver { center.removeObserver(unmountObserver) }
    }

    private func refreshObservedDirectories() {
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                            options: [.skipHiddenVolumes]) ?? []
        FIFinderSyncController.default().directoryURLs = Self.observedDirectoryURLs(mountedVolumes: mounted)
    }

    static func observedDirectoryURLs(mountedVolumes: [URL]) -> Set<URL> {
        var urls: Set<URL> = [
            URL(fileURLWithPath: "/", isDirectory: true),
            URL(fileURLWithPath: "/Volumes", isDirectory: true)
        ]
        urls.formUnion(mountedVolumes)
        return urls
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
        if actions.count > 256 { actions.removeAll() }
        let submenu = NSMenu()
        for entry in snapshot.entries {
            guard nextTag < Int.max else { break }
            let item = NSMenuItem(title: entry.title, action: #selector(create(_:)), keyEquivalent: "")
            item.image = NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil)
            item.target = self
            item.tag = nextTag
            actions[nextTag] = Action(id: entry.id, directory: directory)
            nextTag += 1
            submenu.addItem(item)
        }
        if menuKind == .toolbarItemMenu { return submenu }
        let menu = NSMenu()
        let parent = NSMenuItem(title: strings.title, action: nil, keyEquivalent: "")
        parent.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        parent.submenu = submenu
        menu.addItem(parent)
        return menu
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
