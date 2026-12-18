// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// Adapted from Hidden Bar (https://github.com/consolelabs/hidden), MIT License:
// Copyright (c) 2019 Dwarves Foundation
// Copyright (c) 2026 Console Labs
// See Resources/LICENSE-HiddenBar.txt for license details.

import AppKit
import ApplicationServices

/// Reads other running applications' menu bar status items (`AXExtrasMenuBar`)
/// via the public Accessibility API so macOS 27 native hiding knows which apps
/// sit to the left vs. right of the chevron.
final class MenuBarHideInventory {
    private static let messagingTimeout: Float = 0.1
    private static let retryTimeout: Float = 0.5

    private typealias RunningApp = (pid: pid_t, bundleIdentifier: String?)

    /// Collects all other apps' status items off the main thread and delivers
    /// the snapshot on the main queue.
    func snapshot(completion: @escaping ([MenuBarHideInventoryItem]) -> Void) {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let apps: [RunningApp] = NSWorkspace.shared.runningApplications
            .filter { $0.processIdentifier != ownPID && Self.mayOwnStatusItems(bundleURL: $0.bundleURL, bundleIdentifier: $0.bundleIdentifier) }
            .map { (pid: $0.processIdentifier, bundleIdentifier: $0.bundleIdentifier) }

        DispatchQueue.global(qos: .userInitiated).async {
            let items = Self.collectStatusItems(of: apps)
            DispatchQueue.main.async {
                completion(items)
            }
        }
    }

    private static func mayOwnStatusItems(bundleURL: URL?, bundleIdentifier: String?) -> Bool {
        guard let url = bundleURL else { return bundleIdentifier == nil }
        return !["xpc", "appex"].contains(url.pathExtension)
    }

    private enum AppRead: Equatable {
        case items([MenuBarHideInventoryItem])
        case timedOut
        case refused
    }

    private static func collectStatusItems(of apps: [RunningApp]) -> [MenuBarHideInventoryItem] {
        var results = [AppRead](repeating: .items([]), count: apps.count)
        let lock = NSLock()

        DispatchQueue.concurrentPerform(iterations: apps.count) { index in
            let result = read(apps[index], timeout: messagingTimeout)
            lock.lock()
            results[index] = result
            lock.unlock()
        }

        let timedOutIndices = results.indices.filter { results[$0] == .timedOut }
        if !timedOutIndices.isEmpty {
            DispatchQueue.concurrentPerform(iterations: timedOutIndices.count) { position in
                let index = timedOutIndices[position]
                let result = read(apps[index], timeout: retryTimeout)
                lock.lock()
                results[index] = result
                lock.unlock()
            }
        }

        return results.indices.flatMap { index -> [MenuBarHideInventoryItem] in
            if case .items(let items) = results[index] { return items }
            guard let bundle = apps[index].bundleIdentifier else { return [] }
            return [MenuBarHideInventoryItem(bundleIdentifier: bundle, frame: .zero, isUnreadable: true)]
        }
    }

    private static func read(_ app: RunningApp, timeout: Float) -> AppRead {
        let element = AXUIElementCreateApplication(app.pid)
        AXUIElementSetMessagingTimeout(element, timeout)

        var barValue: CFTypeRef?
        let barError = AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &barValue)
        if barError == .cannotComplete { return .timedOut }
        guard barError == .success, let bar = barValue else {
            var names: CFArray?
            let namesError = AXUIElementCopyAttributeNames(element, &names)
            if namesError == .success, let attrNames = names as? [String],
               !attrNames.contains(kAXRoleAttribute as String) {
                return .refused
            }
            return .items([])
        }

        var childrenValue: CFTypeRef?
        let childrenError = AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenValue)
        if childrenError == .cannotComplete { return .timedOut }
        guard childrenError == .success, let children = childrenValue as? [AXUIElement] else {
            return .items([])
        }

        let isSystemOwner = app.bundleIdentifier.map(MenuBarHideSupport.systemItemOwners.contains) ?? false
        return .items(children.map { child in
            guard let frame = frame(of: child) else {
                return MenuBarHideInventoryItem(bundleIdentifier: app.bundleIdentifier, frame: .zero, isUnreadable: true)
            }
            return MenuBarHideInventoryItem(
                bundleIdentifier: app.bundleIdentifier,
                frame: frame,
                systemIdentifier: isSystemOwner ? identifier(of: child) : nil
            )
        })
    }

    private static func identifier(of element: AXUIElement) -> String? {
        if let id = string(element, "AXIdentifier") { return id }
        var childrenValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue) == .success,
              let child = (childrenValue as? [AXUIElement])?.first else { return nil }
        return string(child, "AXIdentifier")
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success else {
            return nil
        }
        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        return CGRect(origin: position, size: size)
    }
}
