// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import SwiftUI

/// A dedicated transient surface. It doesn't own a System Monitor session
/// and doesn't use the main panel's selection, anchor or visibility state.
final class ExitFlagPopover: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private weak var anchor: NSStatusBarButton?
    private var sleepObserver: AnyCancellable?

    func toggle(on button: NSStatusBarButton) {
        if popover.isShown { close(); return }
        anchor = button
        popover.delegate = self
        popover.animates = false
        popover.behavior = .transient
        popover.appearance = NSApp.appearance
        popover.hasFullSizeContent = PanelSurface.popoverHostsFullSizeContent
        let host = NSHostingController(rootView: ExitFlagPanel())
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        guard popover.isShown else { clear(); return }
        sleepObserver = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
            .sink { [weak self] _ in self?.close() }
    }

    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        // AppKit may dismiss a transient popover before dispatching the
        // mouse-down to its own button. Let the button toggle it once.
        guard let anchor, let event = NSApp.currentEvent,
              event.type == .leftMouseDown || event.type == .rightMouseDown else { return true }
        return !anchor.accessibilityFrame().contains(NSEvent.mouseLocation)
    }

    func close() {
        if popover.isShown { popover.close() }
        else { clear() }
    }

    func popoverDidClose(_ notification: Notification) { clear() }

    private func clear() {
        sleepObserver = nil
        anchor = nil
        popover.contentViewController = nil
        ExitCountryService.shared.setAddressVisible(false)
    }
}
