// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Resolves an Accessibility window element to its WindowServer id and vice versa.
/// Exported by ApplicationServices and SkyLight / HIServices; used by macOS window switchers.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement,
                                   _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

enum AXWindowResolver {
    private typealias CreateWithRemoteTokenFunction =
        @convention(c) (CFData) -> Unmanaged<AXUIElement>?

    private static let createWithRemoteToken: CreateWithRemoteTokenFunction? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2) /* RTLD_DEFAULT */,
                                 "_AXUIElementCreateWithRemoteToken") else {
            return nil
        }
        return unsafeBitCast(symbol, to: CreateWithRemoteTokenFunction.self)
    }()

    static func windowID(for element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    /// Shared by every hidden-Space title read while the switcher opens. The
    /// candidate limit keeps one app with a window that never answers from
    /// spending the time the other apps' titles need.
    static let remoteElementIDLimit: UInt64 = 3_000
    static let remoteLookupBudget: TimeInterval = 0.15
    /// One window the user chose on another Space. Without its element the
    /// switcher falls back to replaying "move a space" one desktop at a time,
    /// which costs seconds, so this single lookup may run longer. Element ids
    /// grow for as long as the app runs: on macOS 26.7 a Safari private window
    /// opened after two others answered at element 5385, after 0.17 s. Here
    /// the deadline ends the scan and the limit is only a safety bound.
    static let chosenWindowIDLimit: UInt64 = 100_000
    static let chosenWindowBudget: TimeInterval = 0.5
    /// A search ahead of the click runs off the main thread, so it may take
    /// as long as an app with very many elements needs.
    static let preparationBudget: TimeInterval = 3
    static let preparationIDLimit: UInt64 = 1_000_000

    static let hiddenWindows = HiddenWindowMemory<AXUIElement>()
    private static let preparationQueue = DispatchQueue(label: "com.vorssaint.hidden-window-search",
                                                        qos: .userInitiated, attributes: .concurrent)

    /// Finds the windows of a preview that sit on hidden Spaces before one is
    /// chosen, so choosing it can raise it directly. Main thread only.
    static func prepareHiddenWindows(_ items: [SwitcherItem]) {
        guard Permissions.shared.accessibility,
              let visibleSpaces = SpaceWindowBridge.topology()?.visibleSpaces else { return }
        for (pid, items) in Dictionary(grouping: items, by: \.windowOwnerPID) {
            let current = Set(items.compactMap(\.windowID))
            let hidden = current.filter { SpaceWindowBridge.isParkedOnHiddenSpace($0, visibleSpaces: visibleSpaces) }
            let wanted = hiddenWindows.beginSearch(hidden: hidden, current: current, pid: pid,
                                                   now: ProcessInfo.processInfo.systemUptime)
            guard !wanted.isEmpty else { continue }
            preparationQueue.async {
                let found = elementsOnHiddenSpace(windowIDs: wanted, pid: pid,
                                                  budget: preparationBudget, limit: preparationIDLimit,
                                                  outlastsTimeouts: true)
                hiddenWindows.finishSearch(for: wanted, found: found, pid: pid,
                                           now: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    /// Resolves the Accessibility element representing `windowID` within `axApp`.
    /// Some apps omit off-Space and fullscreen windows from their published list.
    /// Check main and focused references before opting into remote lookup.
    /// `searchesLonger` is for a single lookup that a whole switch depends on.
    /// Anything that can ask again and again leaves it off.
    static func element(for windowID: CGWindowID, in axApp: AXUIElement, pid: pid_t? = nil,
                        searchesLonger: Bool = false) -> AXUIElement? {
        var appPID: pid_t = 0
        guard windowID != 0,
              AXUIElementGetPid(axApp, &appPID) == .success,
              appPID > 0, appPID != ProcessInfo.processInfo.processIdentifier,
              pid == nil || pid == appPID else { return nil }
        var publishedValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &publishedValue) == .success,
           let publishedWindows = publishedValue as? [AXUIElement] {
            for candidate in publishedWindows {
                if let window = actionElement(candidate, matching: windowID, ownerPID: appPID) {
                    return window
                }
            }
        }

        for attribute in [kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            var attributeValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(axApp, attribute as CFString, &attributeValue) == .success,
               let value = attributeValue,
               CFGetTypeID(value) == AXUIElementGetTypeID() {
                let candidate = (value as! AXUIElement)
                if let window = actionElement(candidate, matching: windowID, ownerPID: appPID) {
                    return window
                }
            }
        }

        guard let pid, let element = resolveRemoteElement(windowID: windowID, pid: pid,
                                                          searchesLonger: searchesLonger) else { return nil }
        // The remote lookup is for a window its app leaves out of the list
        // while the window is still there, on another Space or in full
        // screen. An app also stops listing a window it closed and kept, and
        // that window's element goes on answering: raising it puts the
        // closed window back on screen (issue #4939). A closed window
        // resolves to nothing, whatever the caller meant to do with it.
        guard !SpaceWindowBridge.unlistedWindowWasClosed(windowID, ownerPID: pid,
                                                         isMinimized: { isMinimized(element) })
        else { return nil }
        return element
    }

    /// A pointer callback cannot pay an ordinary timeout for every published
    /// window. Share one deadline across the list, references and candidates,
    /// and stop at the first unanswered message. Never probe remote tokens.
    static func publishedElement(for windowID: CGWindowID, in axApp: AXUIElement,
                                 deadline: TimeInterval) -> AXUIElement? {
        var pid: pid_t = 0
        guard windowID != 0, deadline.isFinite,
              AXUIElementGetPid(axApp, &pid) == .success,
              pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        for attribute in [kAXWindowsAttribute, kAXMainWindowAttribute, kAXFocusedWindowAttribute] {
            guard prepareForRequest(axApp, deadline: deadline) else { return nil }
            var value: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(axApp, attribute as CFString, &value)
            if result == .cannotComplete { return nil }
            guard result == .success, let value else { continue }
            let candidates: [AXUIElement]
            if attribute as String == kAXWindowsAttribute as String {
                candidates = value as? [AXUIElement] ?? []
            } else if CFGetTypeID(value) == AXUIElementGetTypeID() {
                candidates = [value as! AXUIElement]
            } else {
                continue
            }
            for candidate in candidates {
                guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                guard prepareForRequest(candidate, deadline: deadline) else { continue }
                var id: CGWindowID = 0
                let idResult = _AXUIElementGetWindow(candidate, &id)
                if idResult == .cannotComplete { return nil }
                guard idResult == .success, id == windowID,
                      prepareForRequest(candidate, deadline: deadline) else { continue }
                var role: CFTypeRef?
                let roleResult = AXUIElementCopyAttributeValue(candidate, kAXRoleAttribute as CFString, &role)
                if roleResult == .cannotComplete { return nil }
                guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
                if roleResult == .success, role as? String == kAXWindowRole as String {
                    return candidate
                }
            }
        }
        return nil
    }

    /// A matching child reports its containing window's id too. Verify the role
    /// before returning an action target. Each exact object gets its own timeout;
    /// the matching published reference adds at most one role request.
    private static func actionElement(_ candidate: AXUIElement, matching windowID: CGWindowID,
                                      ownerPID: pid_t) -> AXUIElement? {
        guard AXUIElementSetMessagingTimeout(candidate, 0.35) == .success,
              self.windowID(for: candidate) == windowID,
              isWindow(candidate, ownerPID: ownerPID) else { return nil }
        return candidate
    }

    /// Adapts the shared scan for activation, position and minimize callers.
    /// Restore their ordinary timeout after the short lookup requests.
    private static func resolveRemoteElement(windowID: CGWindowID, pid: pid_t,
                                             searchesLonger: Bool) -> AXUIElement? {
        if let known = hiddenWindows.element(for: windowID, pid: pid) {
            if let window = actionElement(known, matching: windowID, ownerPID: pid) { return window }
            hiddenWindows.forget(windowID)
        }
        guard let element = elementsOnHiddenSpace(
                windowIDs: [windowID], pid: pid,
                budget: searchesLonger ? chosenWindowBudget : remoteLookupBudget,
                limit: searchesLonger ? chosenWindowIDLimit : remoteElementIDLimit)[windowID],
              AXUIElementSetMessagingTimeout(element, 0.35) == .success else { return nil }
        return element
    }

    /// Finds exact AXWindow roots in one bounded scan per app. The undocumented
    /// token contains pid, a zero word, the Cocoa marker, then the element id.
    /// Each IPC uses the remaining deadline; an unresponsive app discards the
    /// batch so callers cannot start title reads against that same stalled app.
    /// The deadline cannot interrupt a synchronous system call already in flight.
    /// `outlastsTimeouts` is for a search nobody waits for: one missed answer
    /// of a busy app then costs that element, not the windows already found.
    /// Partial answers retain short timeouts so title reads can share this budget.
    static func elementsOnHiddenSpace(windowIDs: Set<CGWindowID>, pid: pid_t,
                                      budget: TimeInterval = remoteLookupBudget,
                                      limit: UInt64 = remoteElementIDLimit,
                                      outlastsTimeouts: Bool = false,
                                      isCancelled: () -> Bool = { false }) -> [CGWindowID: AXUIElement] {
        let requestedIDs = windowIDs.subtracting([0])
        guard let createWithRemoteToken, !requestedIDs.isEmpty, budget.isFinite, budget > 0,
              pid > 0, pid != ProcessInfo.processInfo.processIdentifier, !isCancelled() else { return [:] }
        let deadline = ProcessInfo.processInfo.systemUptime + budget
        var found: [CGWindowID: AXUIElement] = [:]
        var token = Data(count: 20)
        for elementID in 0..<limit {
            guard !isCancelled(), ProcessInfo.processInfo.systemUptime < deadline else { break }
            token.withUnsafeMutableBytes { bytes in
                bytes.storeBytes(of: pid, toByteOffset: 0, as: pid_t.self)
                bytes.storeBytes(of: Int32(0), toByteOffset: 4, as: Int32.self)
                bytes.storeBytes(of: Int32(0x636f_636f), toByteOffset: 8, as: Int32.self)
                bytes.storeBytes(of: elementID, toByteOffset: 12, as: UInt64.self)
            }
            guard let element = createWithRemoteToken(token as CFData)?.takeRetainedValue(),
                  !isCancelled(), prepareForRequest(element, deadline: deadline) else { continue }
            var windowID: CGWindowID = 0
            let result = _AXUIElementGetWindow(element, &windowID)
            if result == .cannotComplete, !outlastsTimeouts { return [:] }
            guard result == .success, requestedIDs.contains(windowID), found[windowID] == nil,
                  !isCancelled(), prepareForRequest(element, deadline: deadline) else { continue }
            var role: CFTypeRef?
            let roleResult = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
            if roleResult == .cannotComplete, !outlastsTimeouts { return [:] }
            guard roleResult == .success, role as? String == kAXWindowRole as String else { continue }
            found[windowID] = element
            if found.count == requestedIDs.count { break }
        }
        return found
    }

    /// A zero timeout restores the global default, so an exhausted budget must
    /// skip the request. Timeouts apply only to this exact AX object.
    static func prepareForRequest(_ element: AXUIElement, deadline: TimeInterval) -> Bool {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0 else { return false }
        let timeout = Float(min(0.05, remaining))
        guard timeout > 0 else { return false }
        return AXUIElementSetMessagingTimeout(element, timeout) == .success
    }

    /// Callers pass only references the app itself named as windows. Premiere
    /// Pro 2026 gives its project window the layout area role, and it must
    /// stay an action target. In any other app a layout area is a child that
    /// reports its containing window's id, so it never stands in for the window.
    private static func isWindow(_ element: AXUIElement, ownerPID: pid_t) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success,
              let role = value as? String else { return false }
        if role == kAXWindowRole as String { return true }
        // Only an element with another role pays for the app lookup.
        return SwitcherSupport.describesWindow(role: role, bundleIdentifier: bundleIdentifier(of: ownerPID))
    }

    private static func bundleIdentifier(of pid: pid_t) -> String? {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }

    /// Nil when the window does not answer: an unread state is not a
    /// restored window.
    private static func isMinimized(_ element: AXUIElement) -> Bool? {
        var minimized: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString,
                                            &minimized) == .success else { return nil }
        return minimized as? Bool
    }
}
