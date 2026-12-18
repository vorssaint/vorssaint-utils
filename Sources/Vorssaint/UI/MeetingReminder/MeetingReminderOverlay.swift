// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI

/// One borderless panel per display, just under pop-up menus, so the
/// reminder sits above the menu bar, the Dock and full-screen apps on every
/// Space while its own Snooze menu still opens on top. The display under the pointer gets the meeting card;
/// the others get the backdrop alone.
///
/// The main panel becomes key without activating the app. Keystrokes then go
/// to the reminder: typing that was meant for a window behind it cannot
/// land in that hidden window.
final class MeetingReminderOverlay {
    static let shared = MeetingReminderOverlay()

    private var panels: [NSPanel] = []
    /// Panels still fading out; a new build removes them at once.
    private var closing: [NSPanel] = []
    private var builtFrames: [NSRect] = []
    private var screenObserver: NSObjectProtocol?
    private var keyMonitor: Any?

    private init() {}

    var isShowing: Bool { !panels.isEmpty }

    /// Puts the overlay up once; the views follow the service from then on.
    func show() {
        guard !isShowing else { return }
        build(fadeIn: true)
    }

    private func build(fadeIn: Bool) {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return }
        let primary = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.main ?? screens[0]
        (panels + closing).forEach { $0.orderOut(nil) }
        closing = []
        builtFrames = screens.map(\.frame)
        panels = screens.map { makePanel(screen: $0, primary: $0 == primary) }
        for panel in panels {
            if fadeIn {
                panel.alphaValue = 0
                panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.35
                    panel.animator().alphaValue = 1
                }
            } else {
                panel.orderFrontRegardless()
            }
        }
        panels.first { ($0 as? ReminderPanel)?.isPrimary == true }?.makeKey()
        installObservers()
    }

    func hide() {
        guard isShowing else { return }
        removeObservers()
        let fading = panels
        closing += fading
        panels = []
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            fading.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: { [weak self] in
            fading.forEach { $0.orderOut(nil) }
            self?.closing.removeAll { panel in fading.contains { $0 === panel } }
        })
    }

    private func makePanel(screen: NSScreen, primary: Bool) -> NSPanel {
        let panel = ReminderPanel(contentRect: screen.frame,
                                  styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel.isPrimary = primary
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let host = FirstClickHostingView(rootView: MeetingReminderView(showsCard: primary))
        host.frame = NSRect(origin: .zero, size: screen.frame.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        panel.setFrame(screen.frame, display: false)
        return panel
    }

    private func installObservers() {
        if screenObserver == nil {
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self, self.isShowing, NSScreen.screens.map(\.frame) != self.builtFrames else { return }
                self.build(fadeIn: false)
            }
        }
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isShowing, event.window is ReminderPanel else { return event }
                if self.handleKey(event) { return nil }
                // Tab, Space, Return and the arrows still move between and
                // press the buttons, for Full Keyboard Access and VoiceOver.
                // Any other key stops here.
                return Self.navigationKeys.contains(event.keyCode) ? event : nil
            }
        }
    }

    private func removeObservers() {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// Tab, Space, Return, keypad Enter and the four arrows.
    private static let navigationKeys: Set<UInt16> = [48, 49, 36, 76, 123, 124, 125, 126]

    /// Returns whether the key was a shortcut. A held key acts once, so it
    /// cannot run through every meeting on screen.
    private func handleKey(_ event: NSEvent) -> Bool {
        let service = MeetingReminderService.shared
        guard !event.isARepeat,
              UserDefaults.standard.bool(forKey: DefaultsKey.meetingReminderKeyboard),
              let meeting = service.shown.first,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if event.keyCode == 53 { service.dismiss(meeting); return true }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "j" where meeting.link != nil: service.join(meeting); return true
        case "s": service.snooze(meeting, minutes: MeetingReminderSupport.snoozePresets[0]); return true
        default: return false
        }
    }

    private final class ReminderPanel: OverlayPanel {
        var isPrimary = false
        override var canBecomeKey: Bool { isPrimary }
        override var canBecomeMain: Bool { false }
    }

    /// Buttons act on the first click even though the panel never activates the app.
    private final class FirstClickHostingView: NSHostingView<MeetingReminderView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
