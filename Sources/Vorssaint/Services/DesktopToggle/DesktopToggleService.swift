// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Foundation

/// Toggles a Windows-style "Show Desktop" (Win+D) shortcut.
///
/// First press minimizes the visible windows on the target display(s);
/// second press restores exactly the windows that were minimized by this
/// service, leaving windows the user minimized manually untouched.
///
/// Scope is controlled by `DefaultsKey.showDesktopScopeAllDisplays`:
/// - false (default): only windows on the display under the pointer / main screen
/// - true: all connected displays
final class DesktopToggleService: ObservableObject {
    static let shared = DesktopToggleService()

    @Published private(set) var isActive = false

    /// Carbon hot-key reference.
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?

    /// Serialises `toggle()` invocations so two key events don't start
    /// minimizing/restoring at the same time.
    private let toggleQueue = DispatchQueue(label: "vorssaint.desktop-toggle", qos: .userInitiated)

    /// The shortcut actually registered, kept for unregistering the old handler
    /// when the user changes it while the service is running.
    private var currentShortcut: GlobalShortcut?

    /// Windows minimized by the first press, keyed by (pid, windowID).
    /// Used to restore only our own action, like Win+D does.
    private var minimizedWindows: [MinimizedWindow] = []

    private let defaults = UserDefaults.standard

    struct MinimizedWindow: Hashable {
        let pid: pid_t
        let windowID: CGWindowID
    }

    private init() {}

    // MARK: - Lifecycle

    func sync() {
        let enabled = defaults.bool(forKey: DefaultsKey.showDesktopEnabled)
        let shortcut = GlobalShortcut(storageValue: defaults.string(forKey: DefaultsKey.showDesktopShortcut) ?? "")
            ?? GlobalShortcut.showDesktopDefault

        guard enabled, Permissions.shared.accessibility else {
            unregisterHotKey()
            removeEventHandler()
            clearSnapshot()
            return
        }

        guard currentShortcut != shortcut else { return }
        unregisterHotKey()
        registerHotKey(for: shortcut)
        currentShortcut = shortcut
    }

    func stop() {
        unregisterHotKey()
        removeEventHandler()
        clearSnapshot()
    }

    // MARK: - Hot-key management

    private func registerHotKey(for shortcut: GlobalShortcut) {
        installEventHandlerIfNeeded()

        let signature = OSType(0x5644534B) // "VDSK"
        var hotKeyID = EventHotKeyID()
        hotKeyID.signature = signature
        hotKeyID.id = 1

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.keyCode),
            shortcut.modifiers.carbonFlags,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRef = ref
            isActive = true
        } else {
            hotKeyRef = nil
            isActive = false
        }
    }

    private func unregisterHotKey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        currentShortcut = nil
        isActive = false
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandler == nil else { return }

        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData -> OSStatus in
            guard let userData else { return noErr }
            let service = Unmanaged<DesktopToggleService>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in
                service.toggle()
            }
            return noErr
        }, 1, &eventSpec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }

    private func removeEventHandler() {
        if let handler = eventHandler {
            RemoveEventHandler(handler)
            eventHandler = nil
        }
    }

    // MARK: - Toggle logic

    func toggle() {
        toggleQueue.sync {
            if !minimizedWindows.isEmpty {
                restoreMinimizedWindows()
            } else {
                minimizeVisibleWindows()
            }
        }
    }

    private func minimizeVisibleWindows() {
        let scopeAll = defaults.bool(forKey: DefaultsKey.showDesktopScopeAllDisplays)
        let targetScreens: [NSScreen] = scopeAll ? NSScreen.screens : [currentTargetScreen()]

        var snapshot: [MinimizedWindow] = []

        // Gather on-screen, non-minimized, non-fullscreen windows in the target screens.
        let windowInfo = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] ?? []

        for info in windowInfo {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  let windowNumber = info[kCGWindowNumber as String] as? CGWindowID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary)
            else { continue }

            // Skip Vorssaint's own windows and overlays.
            if ownerPID == ProcessInfo.processInfo.processIdentifier { continue }

            // Skip windows outside the target screens.
            if !scopeAll {
                let intersectsTarget = targetScreens.contains { $0.frame.intersects(bounds) }
                guard intersectsTarget else { continue }
            }

            // Check minimized/fullscreen state via AX.
            let axApp = AXUIElementCreateApplication(ownerPID)
            AXUIElementSetMessagingTimeout(axApp, 0.35)
            guard let axWindow = AXWindowResolver.element(for: windowNumber, in: axApp, pid: ownerPID) else { continue }

            if minimizedState(of: axWindow) == true { continue }
            if windowIsFullscreen(axWindow) { continue }

            if WindowActivator.setWindowMinimized(true, windowID: windowNumber, pid: ownerPID) {
                snapshot.append(MinimizedWindow(pid: ownerPID, windowID: windowNumber))
            }
        }

        minimizedWindows = snapshot
    }

    private func restoreMinimizedWindows() {
        for entry in minimizedWindows {
            let axApp = AXUIElementCreateApplication(entry.pid)
            AXUIElementSetMessagingTimeout(axApp, 0.35)
            guard let axWindow = AXWindowResolver.element(for: entry.windowID, in: axApp, pid: entry.pid) else { continue }

            // Only restore if it is still minimized (user might have restored it manually).
            if minimizedState(of: axWindow) == false { continue }
            _ = WindowActivator.setWindowMinimized(false, windowID: entry.windowID, pid: entry.pid)
        }
        clearSnapshot()
    }

    private func clearSnapshot() {
        minimizedWindows.removeAll()
    }

    // MARK: - Helpers

    private func currentTargetScreen() -> NSScreen {
        // Use the screen under the mouse pointer; fall back to the main screen.
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
            ?? NSScreen()
    }

    private func minimizedState(of axWindow: AXUIElement) -> Bool? {
        SwitcherActivationTargetWindow.minimizedState(of: axWindow)
    }

    private func windowIsFullscreen(_ axWindow: AXUIElement) -> Bool {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(axWindow, "AXFullScreen" as CFString, &value) == .success,
           let value,
           CFGetTypeID(value) == CFBooleanGetTypeID(),
           CFBooleanGetValue((value as! CFBoolean)) {
            return true
        }
        return false
    }
}