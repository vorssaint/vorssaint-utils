// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// Adds a desktop the way a person does: opens Mission Control and presses its
/// own Add Desktop button. macOS has no public call for it, and the private
/// ones only work with System Integrity Protection off. Needs Accessibility.
enum NewDesktopCreator {
    private static let timeout: TimeInterval = 2.5
    private static let step: TimeInterval = 0.12

    /// The ordinary desktops now, every display together.
    private static func desktops() -> Set<UInt64> {
        guard let topology = SpaceWindowBridge.topology() else { return [] }
        return topology.displays.reduce(into: Set<UInt64>()) {
            $0.formUnion(Set($1.spaces).subtracting($1.fullscreenSpaces))
        }
    }

    /// Calls back with the new desktop's id, or nil when none appeared.
    static func create(completion: @escaping (UInt64?) -> Void) {
        guard AXIsProcessTrusted(), SpaceWindowBridge.topology() != nil else { completion(nil); return }
        let before = desktops()
        let wasOpen = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.apple.dock" }
        guard wasOpen else { completion(nil); return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
        let deadline = Date().addingTimeInterval(timeout)
        var pressed = false
        func poll() {
            if !pressed, let button = addButton() {
                pressed = AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
            }
            let added = desktops().subtracting(before)
            if let new = added.first {
                closeMissionControl()
                completion(new)
            } else if Date() >= deadline {
                closeMissionControl()
                completion(nil)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + step, execute: poll)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: poll)
    }

    /// Mission Control's Add Desktop button, in the Dock's accessibility tree.
    private static func addButton() -> AXUIElement? {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        return find(in: root, depth: 0)
    }

    private static func find(in element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 7 else { return nil }
        func text(_ attribute: String) -> String {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
            return (value as? String) ?? ""
        }
        if text(kAXRoleAttribute) == kAXButtonRole,
           text(kAXIdentifierAttribute) == "mc.spaces.add"
            || text(kAXDescriptionAttribute).localizedCaseInsensitiveContains("add desktop") {
            return element
        }
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
              let list = children as? [AXUIElement] else { return nil }
        for child in list { if let found = find(in: child, depth: depth + 1) { return found } }
        return nil
    }

    private static func closeMissionControl() {
        // Escape leaves Mission Control, as it does for a person.
        for down in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap)
        }
    }
}
