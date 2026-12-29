// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The native menu bar item of one pinned control: a click acts, a secondary
/// or Control-click opens a menu that is built for that click and dropped.
final class PinnedStatusItem: NSObject, PinnedControlPresenter {
    private static let autosavePrefix = "VorssaintPin"

    var onPrimaryClick: (() -> Void)?
    var commands: (() -> [MenuBarControlCommand])?
    var onUnpin: (() -> Void)?
    /// Makes room for the menu, then opens it.
    var beforeMenu: (@escaping () -> Void) -> Void = { $0() }

    /// The app's own rows, which end every item's menu: with the app icon
    /// hidden this menu is the way back to Settings and Quit. One list per
    /// group; the first follows the unpin row.
    private let appCommands: () -> [[MenuBarControlCommand]]
    private let item: NSStatusItem
    private var visibility: NSKeyValueObservation?
    private weak var openMenu: NSMenu?
    private var isRemoved = false

    init(control: MenuBarControl, appCommands: @escaping () -> [[MenuBarControlCommand]]) {
        self.appCommands = appCommands
        // Square, so switching symbols never moves the neighbors.
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        // macOS files the position the person drags it to under this name.
        item.autosaveName = "\(Self.autosavePrefix).\(control.id)"
        item.behavior = .removalAllowed
        item.isVisible = true
        if let button = item.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.identifier = NSUserInterfaceItemIdentifier("\(Self.autosavePrefix).\(control.id)")
        }
        // Dragged out of the bar with Command held: the person removed it, so
        // the pin goes too instead of coming back on the next launch.
        visibility = item.observe(\.isVisible, options: [.new]) { [weak self] _, change in
            guard change.newValue == false else { return }
            DispatchQueue.main.async {
                guard let self, !self.isRemoved, !self.item.isVisible else { return }
                self.onUnpin?()
            }
        }
    }

    /// A plain press on a tool's own button. The click it starts closes the
    /// tool, so the tool must not close by itself first as if the press were
    /// outside it: the click would find it closed and open it again.
    static func takesPress(_ event: NSEvent, for id: String) -> Bool {
        event.type == .leftMouseDown && !event.modifierFlags.contains(.control)
            && (NSApp.delegate as? AppDelegate)?.isOverPinnedItem(id, NSEvent.mouseLocation) == true
    }

    /// What a panel opened from this item hangs from.
    var button: NSStatusBarButton? { isRemoved ? nil : item.button }

    func show(title: String, state: MenuBarControlState) {
        guard let button = item.button else { return }
        let strings = FeatureStrings.menuBarPins(L10n.shared.language)
        let value: String?
        switch state.value {
        case .none: value = nil
        case .off: value = state.detail ?? strings.stateOff
        case .on: value = state.detail ?? strings.stateOn
        case .unknown: value = state.detail
        }
        let label = value.map { "\(title): \($0)" } ?? title
        button.image = Self.image(for: state)
        button.appearsDisabled = state.isDimmed
        let description = [label, state.problem].compactMap { $0 }.joined(separator: "\n")
        button.toolTip = description
        button.setAccessibilityLabel(description)
        // Assistive technology has no secondary click on a status item.
        button.setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: L10n.shared.s.keepAwakeOptions) { [weak self] in
                DispatchQueue.main.async { self?.showMenu() }
                return true
            },
        ])
    }

    private static func image(for state: MenuBarControlState) -> NSImage? {
        if state.problem == nil, let name = state.imageName, let image = bundledImage(name) { return image }
        let symbol = state.problem == nil ? state.symbolName : "exclamationmark.triangle"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        image?.isTemplate = true
        return image
    }

    /// Both scales go into one image; the 1x file alone would blur on Retina.
    static func bundledImage(_ name: String) -> NSImage? {
        let reps = [name, "\(name)@2x"].compactMap { file in
            Bundle.main.url(forResource: file, withExtension: "png", subdirectory: "Images")
                .flatMap { try? Data(contentsOf: $0) }
                .flatMap { NSBitmapImageRep(data: $0) }
        }
        guard let first = reps.first else { return nil }
        let image = NSImage(size: NSSize(width: first.pixelsWide, height: first.pixelsHigh))
        for rep in reps {
            rep.size = image.size
            image.addRepresentation(rep)
        }
        image.isTemplate = true
        return image
    }

    func remove() {
        guard !isRemoved else { return }
        isRemoved = true
        visibility = nil
        openMenu?.cancelTracking()
        item.menu = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true) {
            showMenu()
        } else {
            onPrimaryClick?()
        }
    }

    private func showMenu() {
        beforeMenu { [weak self] in self?.presentMenu() }
    }

    private func presentMenu() {
        guard !isRemoved, let button = item.button else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let unpin = MenuBarControlCommand(title: FeatureStrings.menuBarPins(L10n.shared.language).unpin) { [weak self] in
            self?.onUnpin?()
        }
        var groups = appCommands()
        groups[0].insert(unpin, at: 0)
        for group in [commands?() ?? []] + groups where !group.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for command in group {
                menu.addItem(menuItem(command.title, checked: command.isChecked, run: command.run))
            }
        }
        openMenu = menu
        item.menu = menu
        button.performClick(nil)
        DispatchQueue.main.async { [weak self] in self?.item.menu = nil }
    }

    private func menuItem(_ title: String, checked: Bool = false, run: (() -> Void)?) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: run == nil ? nil : #selector(runCommand(_:)),
                                  keyEquivalent: "")
        menuItem.target = self
        menuItem.isEnabled = run != nil
        menuItem.state = checked ? .on : .off
        menuItem.representedObject = run
        return menuItem
    }

    @objc private func runCommand(_ sender: NSMenuItem) {
        guard !isRemoved, let run = sender.representedObject as? () -> Void else { return }
        run()
    }
}
