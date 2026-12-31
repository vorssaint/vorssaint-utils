// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The order belongs to macOS. Only our tray and its adjacent spacer
/// status items change. Other apps keep their own icons, menus and actions.
final class MenuBarTrayController: NSObject, ObservableObject {
    static let shared = MenuBarTrayController()
    @Published private(set) var collapsed = true
    private var arrow: NSStatusItem?
    private var outsideClick: Any?
    private var globalMotion: Any?
    private var localMotion: Any?
    private var pending: DispatchWorkItem?
    private var pointerState = MenuBarTrayLayout.Pointer.away
    private var suppressHover = false
    private var dragMonitor: Any?
    private var guide: NSPanel?
    private var guideTimeout: DispatchWorkItem?
    private var spaces: [NSStatusItem] = []

    func syncWithPreferences() {
        let defaults = UserDefaults.standard
        guard AppFeature.menuBarTray.isAvailable, defaults.bool(forKey: DefaultsKey.menuBarTrayEnabled) else {
            NotificationCenter.default.removeObserver(self)
            cancelTransition()
            if let globalMotion { NSEvent.removeMonitor(globalMotion) }
            if let localMotion { NSEvent.removeMonitor(localMotion) }
            globalMotion = nil
            localMotion = nil
            suppressHover = false
            pointerState = .away
            removeItems()
            stopMonitoring()
            collapsed = true
            return
        }
        if globalMotion == nil {
            globalMotion = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
                self?.pointerMoved()
            }
            localMotion = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
                self?.pointerMoved()
                return event
            }
        }
        if arrow == nil {
            NotificationCenter.default.addObserver(self, selector: #selector(layout),
                name: NSApplication.didChangeScreenParametersNotification, object: nil)
        }
        layout()
    }

    // No idle timer. Only schedule work when the pointer crosses a boundary.
    private func location() -> MenuBarTrayLayout.Pointer {
        let point = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
              point.y >= screen.frame.maxY - max(screen.safeAreaInsets.top, NSStatusBar.system.thickness)
        else { return .away }
        guard let button = arrow?.button else { return .bar }
        let frame = button.window?.convertToScreen(button.convert(button.bounds, to: nil))
        return StatusItemAnchorSupport.statusItemPoint(point, on: screen.frame,
            accessibilityFrame: button.accessibilityFrame(), reportedFrame: frame,
            bounds: button.bounds, flipped: button.isFlipped) == nil ? .bar : .icon
    }

    private func cancelTransition() {
        pending?.cancel()
        pending = nil
    }

    private func pointerMoved(force: Bool = false) {
        let next = location()
        guard force || next != pointerState else { return }
        pointerState = next
        if next != .icon { suppressHover = false }
        cancelTransition()
        guard let delay = MenuBarTrayLayout.delay(collapsed: collapsed, pointer: next, suppressed: suppressHover)
        else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.arrow != nil else { return }
            guard self.location() == next, NSEvent.pressedMouseButtons == 0,
                  self.collapsed || !NSEvent.modifierFlags.contains(.command) else {
                self.pointerMoved(force: true)
                return
            }
            self.toggle()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @objc func toggle() {
        guard arrow != nil else { return }
        cancelTransition()
        collapsed.toggle()
        suppressHover = collapsed && location() == .icon
        if collapsed { stopMonitoring() } else { monitorDismissal() }
        layout()
        pointerMoved(force: true)
    }

    // Monitor clicks only during an explicit reveal. A click in the menu
    // bar must reach the original app without moving its popover anchor.
    private func monitorDismissal() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self else { return }
            if event.type == .leftMouseDragged && event.modifierFlags.contains(.command) {
                self.showGuide()
            } else {
                self.hideGuide()
            }
        }
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            self?.dismissOutsideBar()
        }
    }

    private func dismissOutsideBar() {
        let point = NSEvent.mouseLocation
        guard !collapsed, !NSEvent.modifierFlags.contains(.command), !NSScreen.screens.contains(where: {
            $0.frame.contains(point) && point.y >= $0.frame.maxY - max($0.safeAreaInsets.top, NSStatusBar.system.thickness)
        }) else { return }
        toggle()
    }

    // Show a hint during the user’s own Command-drag. macOS handles the drop.
    private func showGuide() {
        let point = NSEvent.mouseLocation
        guard !collapsed, let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
              location() != .away else { hideGuide(); return }
        // MenuBarAgent can leave both window and AX frames at creation coordinates.
        // Describe the visible line instead of guessing which side the pointer is on.
        let message = MenuBarTrayStrings(L10n.shared.language).chooseSide
        let barBottom = screen.frame.maxY - max(screen.safeAreaInsets.top, NSStatusBar.system.thickness)
        if guide == nil {
            let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.ignoresMouseEvents = true
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .popUpMenu
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            let view = NSView()
            view.wantsLayer = true
            view.layer?.cornerRadius = 10
            view.layer?.masksToBounds = true
            let label = NSTextField(labelWithString: "")
            label.font = .systemFont(ofSize: 15, weight: .semibold)
            label.alignment = .center
            label.textColor = .white
            view.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.90).cgColor
            view.addSubview(label)
            panel.contentView = view
            guide = panel
        }
        guard let guide, let label = guide.contentView?.subviews.compactMap({ $0 as? NSTextField }).first else { return }
        if label.stringValue != message || !guide.isVisible {
            label.stringValue = message
            let width = min(screen.frame.width - 24, ceil(label.intrinsicContentSize.width) + 30)
            let x = min(screen.frame.maxX - width - 10, max(screen.frame.minX + 10, point.x - width / 2))
            guide.setFrame(NSRect(x: x, y: barBottom - 48, width: width, height: 40), display: true)
            label.frame = NSRect(x: 8, y: 10, width: width - 16, height: 20)
            guide.orderFrontRegardless()
        }
        guideTimeout?.cancel()
        let timeout = DispatchWorkItem { [weak self] in self?.hideGuide() }
        guideTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: timeout)
    }

    private func hideGuide() {
        guideTimeout?.cancel()
        guideTimeout = nil
        guide?.orderOut(nil)
    }

    private func stopMonitoring() {
        if let dragMonitor { NSEvent.removeMonitor(dragMonitor) }
        dragMonitor = nil
        hideGuide()
        guide = nil
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
    }

    private func removeItems() {
        for space in spaces.reversed() {
            space.length = 1
            NSStatusBar.system.removeStatusItem(space)
        }
        spaces.removeAll()
        if let arrow { NSStatusBar.system.removeStatusItem(arrow) }
        arrow = nil
    }

    @objc private func layout() {
        let modern: Bool
        if #available(macOS 27, *) { modern = true } else { modern = false }
        let buttonWindow = arrow?.button?.window
        let inset = buttonWindow.flatMap { window -> CGFloat? in
            guard let screen = window.screen, screen.frame.contains(window.frame.origin) else { return nil }
            return screen.frame.maxX - window.frame.minX
        }
        let lengths = MenuBarTrayLayout.lengths(displays: NSScreen.screens.map { screen in
            .init(width: screen.frame.width, statusWidth: screen.auxiliaryTopRightArea?.width ?? screen.frame.width)
        }, modern: modern, inset: inset ?? 0)
        // During display reconfiguration AppKit may briefly report no screens.
        guard !lengths.isEmpty else {
            for space in spaces { space.length = 1 }
            return
        }
        if arrow == nil {
            let item = NSStatusBar.system.statusItem(withLength: 18)
            item.autosaveName = "VorssaintTrayV2Arrow"
            item.button?.target = self
            item.button?.action = #selector(toggle)
            item.isVisible = true
            arrow = item
            // Let AppKit place the tray before measuring the available gap.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.arrow != nil, self.collapsed else { return }
                self.layout()
            }
        }
        // New items register on the left. Stable names let macOS restore the
        // divider and the user's Command-drag order after relaunch.
        while spaces.count < lengths.count {
            let item = NSStatusBar.system.statusItem(withLength: 1)
            item.autosaveName = "VorssaintTrayV2Space.\(spaces.count)"
            item.button?.setAccessibilityElement(false)
            spaces.append(item)
            item.isVisible = true
        }
        while spaces.count > lengths.count {
            let item = spaces.removeLast()
            item.length = 1
            NSStatusBar.system.removeStatusItem(item)
        }
        let copy = MenuBarTrayStrings(L10n.shared.language)
        for (space, width) in zip(spaces, lengths) {
            // Keep the same registration and ordering throughout a fold.
            // Removing a spacer lets MenuBarAgent reinsert it past the icons.
            let divider = !collapsed && space === spaces.last
            space.button?.image = divider ? NSImage(systemSymbolName: "line.vertical", accessibilityDescription: copy.drag) : nil
            space.button?.title = divider && space.button?.image == nil ? "│" : ""
            space.button?.toolTip = divider ? copy.drag : nil
            space.button?.setAccessibilityElement(divider)
            space.button?.setAccessibilityLabel(divider ? copy.drag : nil)
            let length = MenuBarTrayLayout.slotWidth(width, collapsed: collapsed, divider: divider)
            if space.length != length { space.length = length }
        }
        let label = copy.title + " · " + (collapsed ? copy.expand : copy.collapse)
        arrow?.button?.image = NSImage(systemSymbolName: collapsed ? "tray.full.fill" : "tray",
                                       accessibilityDescription: label)
        arrow?.button?.toolTip = label
        arrow?.button?.setAccessibilityLabel(label)
    }
}
