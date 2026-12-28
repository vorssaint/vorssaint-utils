// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import ApplicationServices
import Foundation

/// Reads every menu command with a keyboard shortcut from another app's menu
/// bar. Nothing opens on screen, and the walk belongs on a background queue:
/// each step waits for the app that owns the menus.
enum CheatSheetMenuReader {
    struct Result {
        var groups: [CheatSheetGroup] = []
        var commands: [Int: AXUIElement] = [:]
    }

    private static let maximumDepth = 6
    /// Bookmark and history menus can hold thousands of entries.
    private static let maximumVisits = 6_000
    private static let timeLimit: TimeInterval = 2.5
    private static let messagingTimeout: Float = 0.35

    private static let attributes = [
        kAXRoleAttribute, kAXTitleAttribute, kAXChildrenAttribute, kAXMenuItemCmdCharAttribute,
        kAXMenuItemCmdGlyphAttribute, kAXMenuItemCmdVirtualKeyAttribute,
        kAXMenuItemCmdModifiersAttribute,
    ] as CFArray

    static func read(pid: pid_t, isCancelled: @escaping () -> Bool) -> Result {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return Result() }
        var walk = Walk(isCancelled: isCancelled, deadline: Date().addingTimeInterval(timeLimit))
        // The first menu is the Apple menu, which belongs to macOS.
        for menu in Node(value as! AXUIElement).children.dropFirst() {
            let node = Node(menu)
            guard let title = node.title, !title.isEmpty else { continue }
            walk.items = []
            for child in node.children { walk.collect(child, submenus: [], depth: 1) }
            if !walk.items.isEmpty {
                walk.result.groups.append(CheatSheetGroup(title: title, items: walk.items))
            }
            if walk.isOver { break }
        }
        return walk.result
    }

    static func press(_ command: AXUIElement) {
        AXUIElementPerformAction(command, kAXPressAction as CFString)
    }

    private struct Walk {
        let isCancelled: () -> Bool
        let deadline: Date
        var result = Result()
        var items: [CheatSheetItem] = []
        var visits = 0

        init(isCancelled: @escaping () -> Bool, deadline: Date) {
            self.isCancelled = isCancelled
            self.deadline = deadline
        }

        var isOver: Bool { visits >= maximumVisits || isCancelled() || Date() >= deadline }

        mutating func collect(_ element: AXUIElement, submenus: [String], depth: Int) {
            guard depth <= maximumDepth, !isOver else { return }
            visits += 1
            let node = Node(element)
            if node.role == kAXMenuRole {
                for child in node.children { collect(child, submenus: submenus, depth: depth + 1) }
                return
            }
            guard node.role == kAXMenuItemRole, let title = node.title, !title.isEmpty else { return }
            // A title that only opens another menu is not a command.
            guard node.children.isEmpty else {
                for child in node.children {
                    collect(child, submenus: submenus + [title], depth: depth + 1)
                }
                return
            }
            guard let shortcut = node.shortcut else { return }
            let id = result.commands.count
            result.commands[id] = element
            items.append(CheatSheetItem(id: id, title: title, submenus: submenus, shortcut: shortcut))
        }
    }

    /// One element, read in a single round trip to its app.
    private struct Node {
        private let values: [CFTypeRef]

        init(_ element: AXUIElement) {
            // The timeout is per element, so a hung app is on a short leash
            // for every one of them.
            AXUIElementSetMessagingTimeout(element, messagingTimeout)
            var raw: CFArray?
            let status = AXUIElementCopyMultipleAttributeValues(element, attributes,
                                                                AXCopyMultipleAttributeOptions(), &raw)
            // An attribute the element lacks comes back as an error value in
            // its place, which the type checks below turn into nil.
            values = status == .success ? (raw as? [CFTypeRef]) ?? [] : []
        }

        var role: String? { string(0) }
        var title: String? { string(1)?.trimmingCharacters(in: .whitespacesAndNewlines) }

        var children: [AXUIElement] {
            guard values.count > 2, CFGetTypeID(values[2]) == CFArrayGetTypeID() else { return [] }
            return (values[2] as? [AXUIElement]) ?? []
        }

        var shortcut: String? {
            CheatSheetSupport.shortcut(character: string(3), glyph: number(4), virtualKey: number(5),
                                       modifiers: number(6) ?? 0)
        }

        private func string(_ index: Int) -> String? {
            guard values.count > index, CFGetTypeID(values[index]) == CFStringGetTypeID() else { return nil }
            return values[index] as? String
        }

        private func number(_ index: Int) -> Int? {
            guard values.count > index, CFGetTypeID(values[index]) == CFNumberGetTypeID() else { return nil }
            return values[index] as? Int
        }
    }
}
