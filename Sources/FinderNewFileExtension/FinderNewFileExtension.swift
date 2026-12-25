// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import FinderSync
import notify

@objc(FinderNewFileExtension)
final class FinderNewFileExtension: FIFinderSync {
    private enum Action {
        case copy(FinderPathFormat, URL)
        // Finder can omit the toolbar's target in a File Provider folder.
        case create(UUID, URL?)
    }

    // Finder serializes menu items. Tags survive; representedObject may not.
    // Never reuse a tag, even when old menu snapshots are discarded.
    private var actions: [Int: Action] = [:]
    private var nextTag = 1
    private var volumeWatcher: FinderNewFileVolumeWatcher?

    override init() {
        super.init()
        // Finder manages observation; there is no filesystem crawl.
        volumeWatcher = FinderNewFileVolumeWatcher { FIFinderSyncController.default().directoryURLs = $0 }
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
        let selection = menuKind == .contextualMenuForItems ? controller.selectedItemURLs() : nil
        let directory = Self.destination(for: menuKind, snapshot: snapshot,
                                         target: controller.targetedURL,
                                         selection: { selection })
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
            let item = NSMenuItem(title: entry.title, action: #selector(performAction(_:)), keyEquivalent: "")
            item.image = Self.menuImage(entry.symbol, dark: dark)
            item.target = self
            item.tag = nextTag
            actions[nextTag] = .create(entry.id, directory)
            nextTag += 1
            submenu.addItem(item)
        }
        if menuKind == .toolbarItemMenu { return submenu }
        let menu = NSMenu()
        let parent = NSMenuItem(title: strings.title, action: nil, keyEquivalent: "")
        parent.image = Self.menuImage("doc.badge.plus", dark: dark)
        parent.submenu = submenu
        menu.addItem(parent)
        if let selected = selection?.first, FinderNewFileRequest.isLocalDirectoryURL(selected) {
            guard nextTag <= Int.max - FinderPathFormat.allCases.count else { return menu }
            let paths = Self.pathMenu(language: snapshot.language, dark: dark) { item, format in
                item.target = self
                item.tag = nextTag
                actions[nextTag] = .copy(format, selected)
                nextTag += 1
            }
            menu.addItem(paths)
        }
        return menu
    }

    static func pathMenu(language: String, dark: Bool,
                         configure: (NSMenuItem, FinderPathFormat) -> Void = { _, _ in }) -> NSMenuItem {
        let labels = FinderPathStrings.localized(language)
        let parent = NSMenuItem(title: labels.title, action: nil, keyEquivalent: "")
        parent.image = menuImage("doc.on.doc", dark: dark)
        let submenu = NSMenu()
        for format in FinderPathFormat.allCases {
            let item = submenu.addItem(withTitle: labels.label(for: format),
                                       action: #selector(performAction(_:)), keyEquivalent: "")
            configure(item, format)
        }
        parent.submenu = submenu
        return parent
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

    @objc private func performAction(_ item: NSMenuItem) {
        guard let action = actions.removeValue(forKey: item.tag),
              let snapshot = FinderNewFileExchange.snapshot(), snapshot.enabled,
              !snapshot.entries.isEmpty else { return }
        let request: FinderNewFileRequest
        switch action {
        case let .copy(format, selected):
            request = FinderNewFileRequest(copy: format, item: selected)
        case let .create(id, directory):
            guard snapshot.entries.contains(where: { $0.id == id }) else { return }
            if let directory {
                request = FinderNewFileRequest(customID: id, directory: directory)
            } else {
                request = FinderNewFileRequest(choosingDirectoryFor: id)
            }
        }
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

/// Finder asks for a menu only inside an observed directory, and a directory
/// on the startup disk does not cover the volumes mounted below it. Keep
/// every visible mount point (network shares, external disks) observed.
final class FinderNewFileVolumeWatcher {
    static let workspaceEvents = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                                  NSWorkspace.didRenameVolumeNotification]
    // NSWorkspace may not report network shares. The kernel reports every
    // mount, unmount and mount point rename.
    static let kernelEvents = [kNotifyVFSMount, kNotifyVFSUnmount, kNotifyVFSUpdate]

    private var workspace: NotificationCenter?
    private let mountedVolumes: () -> [URL]
    private let apply: (Set<URL>) -> Void
    private var workspaceObservers: [NSObjectProtocol] = []
    private var kernelTokens: [Int32] = []
    private var observed: Set<URL>?
    private enum RefreshState { case idle, refreshing, pending }
    // A notification during registration is covered by the first snapshot.
    private var refreshState = RefreshState.refreshing

    init(workspace: NotificationCenter? = nil,
         kernelEvents: [String] = FinderNewFileVolumeWatcher.kernelEvents,
         mountedVolumes: @escaping () -> [URL] = FinderNewFileVolumeWatcher.visibleMountPoints,
         apply: @escaping (Set<URL>) -> Void) {
        self.mountedVolumes = mountedVolumes
        self.apply = apply
        Self.onMain { [weak self] in
            self?.start(workspace: workspace ?? NSWorkspace.shared.notificationCenter, kernelEvents: kernelEvents)
        }
    }

    // Keep startup and updates on the same thread without making a posting
    // thread wait for Finder. Preserve synchronous delivery on main.
    private static func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }

    private func start(workspace: NotificationCenter, kernelEvents: [String]) {
        self.workspace = workspace
        let update: () -> Void = { [weak self] in self?.refresh() }
        for name in Self.workspaceEvents {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: nil) { _ in
                Self.onMain(update)
            })
        }
        for name in kernelEvents {
            var token = NOTIFY_TOKEN_INVALID
            let status = notify_register_dispatch(name, &token, .main) { _ in update() }
            if status == NOTIFY_STATUS_OK { kernelTokens.append(token) }
        }
        // Subscribe to both sources before taking the first snapshot.
        refreshState = .idle
        refresh()
    }

    deinit {
        if let workspace { workspaceObservers.forEach(workspace.removeObserver) }
        kernelTokens.forEach { notify_cancel($0) }
    }

    /// One mount is reported by both sources; Finder is told once.
    private func refresh() {
        // A synchronous notification during a read or apply must not let
        // the older snapshot overwrite the newer one.
        guard refreshState == .idle else {
            refreshState = .pending
            return
        }
        repeat {
            refreshState = .refreshing
            let urls = Self.observedDirectoryURLs(mountedVolumes: mountedVolumes())
            if urls != observed {
                observed = urls
                apply(urls)
            }
        } while refreshState == .pending
        refreshState = .idle
    }

    static func observedDirectoryURLs(mountedVolumes: [URL]) -> Set<URL> {
        var urls: Set<URL> = [
            URL(fileURLWithPath: "/", isDirectory: true),
            URL(fileURLWithPath: "/Volumes", isDirectory: true)
        ]
        urls.formUnion(mountedVolumes)
        return urls
    }

    /// Read the kernel's mount table. FileManager's volume list is cached and
    /// can still be stale when a mount or rename notification arrives. This
    /// returns the cached statistics and never waits for a slow server.
    static func visibleMountPoints() -> [URL] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [] }
        // Spare entries cover a volume mounted between the two calls.
        var mounts = Array<statfs>(repeating: .init(), count: Int(count) + 8)
        let filled = getfsstat(&mounts, Int32(mounts.count * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        guard filled > 0 else { return [] }
        return mounts.prefix(Int(filled)).compactMap { mount in
            guard mount.f_flags & UInt32(MNT_DONTBROWSE) == 0 else { return nil }
            return withUnsafeBytes(of: mount.f_mntonname) { name in
                name.baseAddress.map {
                    URL(fileURLWithFileSystemRepresentation: $0.assumingMemoryBound(to: CChar.self),
                        isDirectory: true, relativeTo: nil)
                }
            }
        }
    }
}
